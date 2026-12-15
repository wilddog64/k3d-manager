const ALLOWED_COMMANDS = new Set(['/cluster-up', '/cluster-down', '/cluster-status', '/cluster-diagnose', '/cluster-refresh', '/cluster-resume', '/cleanup-stale-sandbox', '/ask', '/ask-docs', '/papercut', '/claude', '/gemini', '/codex', '/argocd-upgrade', '/hermes-auth', '/k3dm'])
const PAPERCUT_USAGE = 'Usage: /papercut <what snagged>'
const PAPERCUT_REPLY_MS = 2500
const APPROVAL_TTL_SECONDS = 3600
const REAUTH_TTL_SECONDS   = 600
const HERMES_ACTION_ID_RE  = /^[rdcs][0-9]+-[0-9a-f]{8}$/
const HERMES_NONCE_RE      = /^[0-9a-f]{16}$/
const VALID_PROVIDERS   = new Set(['aws', 'gcp', 'az'])
const ALL_PROVIDERS     = new Set(['aws', 'gcp', 'az', 'hostinger'])
const SLACK_TEARDOWN_PROVIDERS = new Set(['aws', 'gcp', 'az'])
const DRY_RUN_TOKENS = new Set(['dry', 'dry-run', '--dry-run', 'dryrun'])
const DOWN_CONSOLE_WORDS = { 'hostinger': 'hostinger', 'k3s-hostinger': 'hostinger', 'hub': 'hub', 'k3d': 'hub' }
const UP_CONSOLE_WORDS = { 'hostinger': 'hostinger', 'k3s-hostinger': 'hostinger' }
const LIFECYCLE_TEXTS = Object.freeze({
  '/cluster-down': {
    usage: "Name the cluster: `/cluster-down <aws|gcp|az>`. Hostinger and the hub are torn down from the operator's laptop console only, never from Slack.",
    hostinger: "`/cluster-down hostinger` is not available from Slack. Tear down Hostinger from the operator's laptop console: `make down CLUSTER_PROVIDER=k3s-hostinger`.",
    hub: "`/cluster-down hub` is not available from Slack. Tear down the hub from the operator's laptop console: `make down CLUSTER_PROVIDER=k3d` (this deletes only the hub).",
    unavailable: "`/cluster-down` from Slack accepts exactly one of `aws`, `gcp`, `az`. Any other cluster is torn down from the operator's laptop console, not from Slack.",
  },
  '/cluster-up': {
    usage: "Name the cluster: `/cluster-up <aws|gcp|az>`. Hostinger is brought up from the operator's laptop console only, never from Slack.",
    hostinger: "`/cluster-up hostinger` is not available from Slack. Bring up Hostinger from the operator's laptop console: `make up CLUSTER_PROVIDER=k3s-hostinger`.",
  },
})
const REFUSAL_REASONS = Object.freeze({ console: 'console-only', unavailable: 'not-from-slack', preview: 'not-from-slack', usage: 'usage' })
const PREVIEW_TEXT = 'A dry-run word is not available from Slack: a preview of `up` still changes the cluster (`make up` goes on to the observability and platform-ops steps). Run any preview from the operator\'s laptop console.'
const NON_ASCII_SPACE_RE = /(?![ \t\n\r\v\f])[\s\p{Cc}\p{Cf}\p{Zs}\p{Zl}\p{Zp}]/u
const ASCII_SPACE_RE = /[ \t\n\r\v\f]+/
const PROVIDER_ALIASES  = { azure: 'az' }
const COMMAND_ROLES     = Object.freeze({
  '/cluster-status': 'reader',
  '/cluster-diagnose': 'reader',
  '/cluster-refresh': 'operator',
  '/cluster-up': 'admin',
  '/cluster-down': 'admin',
  '/cluster-resume': 'admin',
  '/argocd-upgrade': 'admin',
  '/cleanup-stale-sandbox': 'admin',
  '/hermes-auth': 'admin',
  '/ask': 'reader',
  '/ask-docs': 'reader',
  '/papercut': 'admin',
  '/claude': 'reader',
  '/gemini': 'reader',
  '/codex': 'reader',
  '/k3dm': 'admin',
})

function resolveProvider(text, dflt) {
  const t = (text || '').trim().toLowerCase()
  const p = PROVIDER_ALIASES[t] || t
  return ALL_PROVIDERS.has(p) ? p : dflt
}

function resolveProviderStrict(text) {
  const t = (text || '').trim().toLowerCase()
  if (!t) return { error: 'no cluster named' }
  const p = PROVIDER_ALIASES[t] || t
  if (!ALL_PROVIDERS.has(p)) return { error: `unknown cluster \`${t}\`` }
  return { provider: p }
}

function hasOtherSpace(text) {
  return NON_ASCII_SPACE_RE.test(text)
}

function classifyLifecycle(text, up) {
  const lowered = (text || '').toLowerCase()
  if (hasOtherSpace(lowered)) return { kind: up ? 'usage' : 'unavailable' }
  const tokens = lowered.split(ASCII_SPACE_RE).filter(Boolean).map(t => PROVIDER_ALIASES[t] || t)
  const words = up ? UP_CONSOLE_WORDS : DOWN_CONSOLE_WORDS
  for (const t of tokens) if (words[t]) return { kind: 'console', value: words[t] }
  if (tokens.some(t => DRY_RUN_TOKENS.has(t))) return { kind: 'preview' }
  if (tokens.length === 1 && SLACK_TEARDOWN_PROVIDERS.has(tokens[0])) return { kind: 'ok', provider: tokens[0] }
  return { kind: tokens.length && !up ? 'unavailable' : 'usage' }
}

function reportRefusal(event, meta, command, reason, provider, channelId) {
  event.waitUntil(relay('/api/v1/slack-refusal', { command, reason, provider, channel_id: channelId }, meta))
}

function refuseLifecycle(event, meta, command, { kind, value }, channelId, threadTs) {
  const texts = LIFECYCLE_TEXTS[command]
  reportRefusal(event, meta, command, REFUSAL_REASONS[kind], kind === 'console' ? value : '', channelId)
  if (kind === 'preview') return jsonReply(PREVIEW_TEXT, threadTs, true)
  return jsonReply(kind === 'usage' ? `no cluster named\n${texts.usage}` : texts[kind === 'console' ? value : kind], threadTs, true)
}

const CLUSTER_ARG_USAGE = '`hostinger` is the permanent app cluster; `aws`, `gcp` and `az` are ephemeral lab sandboxes.'
const K3DM_USAGE = [
  'Usage: /k3dm <target> [KEY=value …] [confirm]',
  'Examples: /k3dm help · /k3dm status · /k3dm test-all',
  'Use `/k3dm help` to see targets allowed for your role.',
].join('\n')
const CLUSTER_RESUME_USAGE = [
  'Usage: /cluster-resume <cluster>',
  'Clusters: aws, gcp, az',
  'Example: /cluster-resume aws',
  'Resumes a lab sandbox from its last checkpoint.',
].join('\n')
const CLEANUP_USAGE = [
  'Usage: /cleanup-stale-sandbox [preview|confirm|apply]',
  'Examples: /cleanup-stale-sandbox preview · /cleanup-stale-sandbox apply',
  'Preview reports local ACG connection cleanup only: launchd agents, plist files, and the kube context.',
  '`confirm` or `apply` performs the local cleanup; it does not terminate AWS or delete workloads.',
].join('\n')
const ASK_DOCS_USAGE = [
  'Usage: /ask-docs [--sources] <question>',
  'Examples: /ask-docs how does test-all publish metrics?',
  '/ask-docs --sources where is the webhook status documented?',
].join('\n')
const ARGOCD_UPGRADE_USAGE = [
  'Usage: /argocd-upgrade <chart-version> [acg|infra] [confirm]',
  'Examples: /argocd-upgrade 7.9.1 infra confirm · /argocd-upgrade 7.9.1 acg',
  'The infra stage changes shared infrastructure and requires confirm.',
].join('\n')
const CLUSTER_DIAGNOSE_USAGE = [
  'Usage: /cluster-diagnose [cluster] <request>',
  'Clusters: hostinger, aws, gcp, az, hub (default: hostinger)',
  'All pods: /cluster-diagnose hub',
  'List pods: /cluster-diagnose hub pods <namespace>',
  'Describe pod: /cluster-diagnose hub pod <namespace> <pod>',
  'Pod logs: /cluster-diagnose hub logs <namespace> <pod> [container]',
  'Applications: /cluster-diagnose hub apps | app <name> | appsets',
].join('\n')

function parseClusterDiagnose(text) {
  const parts = (text || '').trim().split(/\s+/).filter(Boolean)
  let target = 'hostinger'
  let index = 0
  if (parts[0] && ['hostinger', 'aws', 'gcp', 'az', 'azure', 'hub'].includes(parts[0].toLowerCase())) {
    target = parts[0].toLowerCase() === 'azure' ? 'az' : parts[0].toLowerCase()
    index = 1
  }
  const verb = parts[index] || ''
  if (!verb && index === 1) {
    return { payload: { provider: target, action: 'get-pods-all' } }
  }
  if (!verb) {
    return { error: CLUSTER_DIAGNOSE_USAGE }
  }
  const namespaceFirst = !['pods', 'describe-pod', 'logs', 'apps', 'app', 'appsets'].includes(verb) &&
    ['pod', 'describe-pod', 'logs'].includes(parts[index + 1])
  if (namespaceFirst) {
    index += 1
  }
  const diagnosticVerb = (namespaceFirst ? parts[index] : verb) === 'pod'
    ? 'describe-pod' : (namespaceFirst ? parts[index] : verb)
  if (diagnosticVerb === 'pods') {
    const namespace = namespaceFirst ? parts[index - 1] : parts[index + 1]
    if (!namespace) return { error: 'Usage: /cluster-diagnose [provider|hub] pods <namespace>' }
    return { payload: { provider: target, action: 'get-pods', namespace } }
  }
  if (diagnosticVerb === 'describe-pod') {
    const namespace = namespaceFirst ? parts[index - 1] : parts[index + 1]
    const name = namespaceFirst ? parts[index + 1] : parts[index + 2]
    if (!namespace || !name) return { error: 'Usage: /cluster-diagnose [provider|hub] describe-pod <namespace> <pod>' }
    return { payload: { provider: target, action: 'describe-pod', namespace, name } }
  }
  if (diagnosticVerb === 'logs') {
    const namespace = namespaceFirst ? parts[index - 1] : parts[index + 1]
    const name = namespaceFirst ? parts[index + 1] : parts[index + 2]
    const container = namespaceFirst ? parts[index + 2] : parts[index + 3]
    if (!namespace || !name) return { error: 'Usage: /cluster-diagnose [provider|hub] logs <namespace> <pod> [container]' }
    const payload = { provider: target, action: 'logs', namespace, name }
    if (container) payload.container = container
    return { payload }
  }
  if (verb === 'apps') {
    return { payload: { provider: target, action: 'get-apps' } }
  }
  if (verb === 'app') {
    const name = parts[index + 1] || ''
    if (!name) return { error: 'Usage: /cluster-diagnose [hub] app <name>' }
    return { payload: { provider: target, action: 'describe-app', name } }
  }
  if (verb === 'appsets') {
    return { payload: { provider: target, action: 'get-appsets' } }
  }
  return { error: `${CLUSTER_DIAGNOSE_USAGE}\nUnknown request: ${verb}` }
}

const K3DM_FREE_TEXT_KEYS = new Set(['Q'])

function parseK3dm(text) {
  const parts = []
  let token = '', quoted = false, escaped = false
  for (const char of (text || '').trim()) {
    if (escaped) { token += char; escaped = false; continue }
    if (char === '\\' && quoted) { escaped = true; continue }
    if (char === '"') { quoted = !quoted; continue }
    if (/\s/.test(char) && !quoted) {
      if (token) parts.push(token)
      token = ''
      continue
    }
    token += char
  }
  if (escaped || quoted) return { error: 'Invalid /k3dm quoting: unterminated quoted value or escape. Use double quotes around multiword Q values.' }
  if (token) parts.push(token)
  const target = (parts.shift() || 'help').toLowerCase()
  if (!/^[a-z][a-z0-9-]{0,40}$/.test(target)) return { error: K3DM_USAGE }
  const args = {}
  let confirm = false
  let freeKey = null
  for (const part of parts) {
    if (part.toLowerCase() === 'confirm') {
      if (confirm) return { error: 'Unexpected duplicate confirm token.' }
      confirm = true; freeKey = null; continue
    }
    const m = /^([A-Z][A-Z_]{0,31})=(.{1,256})$/.exec(part)
    if (m) {
      args[m[1]] = m[2]
      freeKey = K3DM_FREE_TEXT_KEYS.has(m[1]) ? m[1] : null
      continue
    }
    if (!freeKey || args[freeKey].length + 1 + part.length > 256) return { error: K3DM_USAGE }
    args[freeKey] += ' ' + part
  }
  return { payload: { target, args, confirm } }
}

async function verifySlack(request, body) {
  const ts  = request.headers.get('X-Slack-Request-Timestamp') || ''
  const sig = request.headers.get('X-Slack-Signature') || ''
  if (!ts || !sig) return false
  if (Math.abs(Date.now() / 1000 - Number(ts)) > 300) return false

  const enc = new TextEncoder()
  const key = await crypto.subtle.importKey(
    'raw', enc.encode(SLACK_SIGNING_SECRET),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']
  )
  const raw = await crypto.subtle.sign('HMAC', key, enc.encode(`v0:${ts}:${body}`))
  const hex = Array.from(new Uint8Array(raw)).map(b => b.toString(16).padStart(2, '0')).join('')
  const expected = `v0=${hex}`
  if (expected.length !== sig.length) return false
  let diff = 0
  for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ sig.charCodeAt(i)
  return diff === 0
}

function constantTimeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}

function approvalsKv() {
  return typeof APPROVALS_KV === 'undefined' ? null : APPROVALS_KV
}

function approverAllowed(userId) {
  const raw = typeof APPROVER_ALLOWLIST === 'undefined' ? '' : String(APPROVER_ALLOWLIST)
  return !!userId && raw.split(',').map(s => s.trim()).filter(Boolean).includes(userId)
}

function drainAuthorized(req) {
  const token = typeof APPROVAL_DRAIN_TOKEN === 'undefined' ? '' : String(APPROVAL_DRAIN_TOKEN)
  if (token.length < 32) return false
  return constantTimeEqual(req.headers.get('Authorization') || '', `Bearer ${token}`)
}

async function handleDrain(req, pathname) {
  if (!drainAuthorized(req)) return new Response('Unauthorized', { status: 401 })
  const kv = approvalsKv()
  if (!kv) return new Response('Approvals not configured', { status: 503 })
  if (req.method === 'GET' && pathname === '/hermes/approvals') {
    const listed = await kv.list({ prefix: 'approval:', limit: 50 })
    const items = []
    for (const key of listed.keys || []) {
      const raw = await kv.get(key.name)
      if (!raw) continue
      let value
      try { value = JSON.parse(raw) } catch (_) { continue }
      items.push({
        action_id: key.name.slice('approval:'.length),
        approved_by: String(value.approved_by || ''),
        approved_at: Number(value.approved_at || 0),
        nonce: String(value.nonce || ''),
        decision: String(value.decision || 'approve'),
      })
    }
    return new Response(JSON.stringify(items), { status: 200, headers: { 'Content-Type': 'application/json' } })
  }
  const match = pathname.match(/^\/hermes\/approvals\/([A-Za-z0-9-]{1,64})$/)
  if (req.method === 'DELETE' && match) {
    await kv.delete(`approval:${match[1]}`)
    return new Response(null, { status: 204 })
  }
  return new Response('Not Found', { status: 404 })
}

async function handleInteractivity(req, event) {
  const body = await req.text()
  if (!await verifySlack(req, body)) return new Response('Unauthorized', { status: 401 })
  let payload
  try { payload = JSON.parse(new URLSearchParams(body).get('payload') || '') } catch (_) {
    return new Response('Bad Request', { status: 400 })
  }
  if (!payload || payload.type !== 'block_actions') return new Response('', { status: 200 })
  const action      = (payload.actions || [])[0] || {}
  const userId      = (payload.user && payload.user.id) || ''
  const responseUrl = payload.response_url || ''
  const [actionId, nonce] = String(action.value || '').split('|')
  if (!['hermes_approve', 'hermes_deny'].includes(action.action_id) ||
      !HERMES_ACTION_ID_RE.test(actionId || '') || !HERMES_NONCE_RE.test(nonce || '')) {
    return new Response('', { status: 200 })
  }
  event.waitUntil((async () => {
    const kv = approvalsKv()
    const decision = action.action_id === 'hermes_approve' ? 'Approve' : 'Deny'
    const cloudRequest = actionId.startsWith('c')
    const dispatchRequest = actionId.startsWith('s')
    if (!kv) return postResponseUrl(responseUrl,
      `⚠️ Your ${decision} of ${actionId} was NOT recorded: Hermes approvals are not configured on the relay`, true, '', false)
    if (!approverAllowed(userId)) return postResponseUrl(responseUrl,
      dispatchRequest
        ? 'You are not authorised to approve or deny agent dispatches.'
        : cloudRequest
        ? `⛔ Your ${decision} of ${actionId} was NOT recorded: you are not authorized to approve or deny cloud requests`
        : `⛔ Your ${decision} of ${actionId} was NOT recorded: you are not authorized to approve or deny Hermes repairs`, true, '', false)
    if (!await kv.get(`reauth:${userId}`)) {
      return postResponseUrl(responseUrl,
        dispatchRequest
          ? 'Run /hermes-auth in the channel (slash commands do not work in threads), then press the button here again.'
          : `🔐 Your ${decision} of ${actionId} was NOT recorded: re-authenticate with /hermes-auth; it lasts 10 minutes and covers the next Approve or Deny, then press again`, true, '', false)
    }
    try {
      await kv.delete(`reauth:${userId}`)
    } catch (_) {
      return postResponseUrl(responseUrl,
        `⚠️ Your ${decision} of ${actionId} was NOT recorded: re-authentication could not be used; run /hermes-auth and try again`, true, '', false)
    }
    if ((cloudRequest || dispatchRequest) && await kv.get(`approval:${actionId}`)) {
      return postResponseUrl(responseUrl, `ℹ️ ${actionId} was already decided; this press was not recorded`, true, '', false)
    }
    if (cloudRequest || dispatchRequest) {
      await kv.put(`approval:${actionId}`,
        JSON.stringify({ approved_by: userId, approved_at: Date.now(), nonce, decision: decision.toLowerCase() }),
        { expirationTtl: APPROVAL_TTL_SECONDS })
      if (dispatchRequest) return replaceResponseUrl(responseUrl, decision === 'Approve'
        ? 'Approved — the dispatch runner picks it up on its next poll.'
        : 'Denied — nothing will run.')
      return replaceResponseUrl(responseUrl, decision === 'Approve'
        ? `✅ ${actionId} approved by <@${userId}> — the cloud bridge runs it on its next poll (up to ~1 min)`
        : `🚫 ${actionId} denied by <@${userId}> — it will not run`)
    }
    if (action.action_id === 'hermes_approve') {
      await kv.put(`approval:${actionId}`,
        JSON.stringify({ approved_by: userId, approved_at: Date.now(), nonce }),
        { expirationTtl: APPROVAL_TTL_SECONDS })
      return replaceResponseUrl(responseUrl, `✅ ${actionId} approved by <@${userId}> — applying on the next Hermes poll (up to ~5 min)`)
    }
    return replaceResponseUrl(responseUrl, `🚫 ${actionId} denied by <@${userId}> — dismissed; Hermes may propose it again`)
  })())
  return new Response('', { status: 200 })
}

async function relay(endpoint, payload, meta = {}) {
  try {
    const resp = await fetch(`${WEBHOOK_URL}${endpoint}`, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${WEBHOOK_TOKEN}`,
        'Content-Type':  'application/json',
        'X-K3DM-Role': meta.role || 'reader',
        'X-K3DM-Actor': meta.actor || 'slack:unknown',
        'X-K3DM-Source-Command': meta.sourceCommand || 'unknown',
      },
      body: JSON.stringify(meta.slackUserId ? { ...payload, slack_user_id: meta.slackUserId } : payload)
    })
    const data = await resp.json().catch(() => ({}))
    if (resp.status === 409) return { ok: false, conflict: data.error || 'cluster job already running' }
    if (resp.status === 403) return { ok: false, conflict: data.error || 'forbidden' }
    if (resp.status === 400) return { ok: false, conflict: data.error || 'bad request' }
    return { ok: resp.ok, conflict: null, data }
  } catch (_) {
    return { ok: false, conflict: null }
  }
}

async function postResponseUrl(url, text, ephemeral = true, threadTs = '', replaceOriginal) {
  if (!url) return
  const body = { text, response_type: ephemeral ? 'ephemeral' : 'in_channel' }
  if (threadTs) body.thread_ts = threadTs
  if (replaceOriginal !== undefined) body.replace_original = replaceOriginal
  await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  }).catch(() => {})
}

function threadOnlyReply(event, responseUrl, text, threadTs) {
  if (!threadTs || !responseUrl) return null
  event.waitUntil(postResponseUrl(responseUrl, text, false, threadTs))
  return new Response('', { status: 200 })
}

async function replaceResponseUrl(url, text) {
  if (!url) return
  await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ text, replace_original: true }),
  }).catch(() => {})
}

function jsonReply(text, threadTs, ephemeral = false) {
  const body = { text, response_type: ephemeral ? 'ephemeral' : 'in_channel' }
  if (threadTs && !ephemeral) body.thread_ts = threadTs
  return new Response(JSON.stringify(body),
    { status: 200, headers: { 'Content-Type': 'application/json' } })
}

addEventListener('fetch', event => {
  event.respondWith(handle(event.request, event))
})

async function handle(req, event) {
  const pathname = new URL(req.url).pathname
  if (pathname === '/hermes/approvals' || pathname.startsWith('/hermes/approvals/')) {
    return handleDrain(req, pathname)
  }
  if (req.method !== 'POST') return new Response('Not Found', { status: 404 })

  if (pathname === '/slack/interactivity') return handleInteractivity(req, event)

  const contentType = req.headers.get('Content-Type') || ''
  const isRootSlackEvent = pathname === '/' && contentType.toLowerCase().includes('application/json')
  if (pathname === '/slack/events' || isRootSlackEvent) {
    const body = await req.text()
    if (!await verifySlack(req, body)) return new Response('Unauthorized', { status: 401 })
    let parsedEvent = null
    try { parsedEvent = JSON.parse(body) } catch (_) { parsedEvent = null }
    const innerEvent = parsedEvent && parsedEvent.type === 'event_callback' ? (parsedEvent.event || {}) : null
    if (innerEvent && (innerEvent.bot_id || innerEvent.subtype)) {
      return new Response('{"ok":true}', { status: 200, headers: { 'Content-Type': 'application/json' } })
    }
    const upstream = await fetch(`${WEBHOOK_URL}/slack/events`, {
      method: 'POST',
      headers: {
        'Content-Type': req.headers.get('Content-Type') || 'application/json',
        'X-Slack-Request-Timestamp': req.headers.get('X-Slack-Request-Timestamp') || '',
        'X-Slack-Signature': req.headers.get('X-Slack-Signature') || '',
      },
      body,
    })
    const text = await upstream.text()
    return new Response(text, {
      status: upstream.status,
      headers: { 'Content-Type': 'application/json' },
    })
  }

  const body = await req.text()
  if (!await verifySlack(req, body)) return new Response('Unauthorized', { status: 401 })

  const p           = new URLSearchParams(body)
  const command     = p.get('command')    || ''
  const text        = (p.get('text')      || '').trim()
  const rawText     = p.get('text')       || ''
  const responseUrl = p.get('response_url') || ''
  const threadTs    = p.get('thread_ts')  || ''
  const channelId   = p.get('channel_id')  || ''
  const userId      = p.get('user_id')    || ''
  const userName    = p.get('user_name')  || ''
  const role        = COMMAND_ROLES[command] || 'reader'
  const actor       = userName ? `slack:${userName}${userId ? `:${userId}` : ''}` : `slack:${userId || 'unknown'}`
  const meta        = { role, actor, sourceCommand: command, slackUserId: userId }

  if (!ALLOWED_COMMANDS.has(command)) return jsonReply(`Unknown command: ${command}`, threadTs)

  if (command === '/hermes-auth') {
    const kv = approvalsKv()
    if (!kv) return jsonReply('⚠️ Hermes approvals are not configured on the relay', threadTs, true)
    if (!approverAllowed(userId)) return jsonReply('⛔ You are not authorized to approve Hermes repairs', threadTs, true)
    await kv.put(`reauth:${userId}`, '1', { expirationTtl: REAUTH_TTL_SECONDS })
    return jsonReply('🔐 Re-authenticated for 10 minutes; this covers your next Approve or Deny.', threadTs, true)
  }

  if (command === '/cluster-up') {
    const upClass = classifyLifecycle(rawText, true)
    if (upClass.kind !== 'ok') return refuseLifecycle(event, meta, command, upClass, channelId, threadTs)
    const { provider, error } = resolveProviderStrict(upClass.provider)
    if (error) return jsonReply(`⚠️ ${error}\nUsage: ${command} <cluster>\nClusters: aws, gcp, az, hostinger\nExample: ${command} aws\n${CLUSTER_ARG_USAGE}`, threadTs, true)
    const payload = { action: 'up', provider, response_url: responseUrl, channel_id: channelId }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/cluster', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict} — use /cluster-status to check progress`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    const _where = provider === 'hostinger'
      ? 'the permanent *Hostinger* app cluster'
      : `the *lab sandbox* (${provider}) — ephemeral learning sandbox`
    return jsonReply(`⏳ Bringing up ${_where}…`, threadTs, true)
  }

  if (command === '/cluster-down') {
    const downClass = classifyLifecycle(rawText, false)
    if (downClass.kind !== 'ok') return refuseLifecycle(event, meta, command, downClass, channelId, threadTs)
    const { provider, error } = resolveProviderStrict(downClass.provider)
    if (error) return jsonReply(`⚠️ ${error}\nUsage: ${command} <cluster>\nClusters: aws, gcp, az, hostinger\nExample: ${command} aws\n${CLUSTER_ARG_USAGE}`, threadTs, true)
    const payload = { action: 'down', provider, response_url: responseUrl, channel_id: channelId }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/cluster', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict} — use /cluster-status to check progress`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    const _what = provider === 'hostinger'
      ? '🛑 Tearing down the *permanent Hostinger* app cluster…'
      : '⏳ Tearing down the *lab sandbox*… — ephemeral learning sandbox only (does not affect Hostinger)'
    return jsonReply(_what, threadTs, true)
  }

  if (command === '/cluster-status') {
    const provider = resolveProvider(text, 'hostinger')
    const payload = { provider, response_url: responseUrl, channel_id: channelId }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/cluster-status', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict}`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    const _where = provider === 'hostinger' ? 'Hostinger' : `lab sandbox (${provider})`
    return jsonReply(`🔍 Checking ${_where} cluster status…`, threadTs, true)
  }

  if (command === '/cluster-diagnose') {
    const parsed = parseClusterDiagnose(text)
    if (parsed.error) return jsonReply(parsed.error, threadTs)
    const payload = { ...parsed.payload, response_url: responseUrl, channel_id: channelId }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/diagnostics', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict}`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    return jsonReply(`🔎 Running \`${parsed.payload.action}\` against *${parsed.payload.provider}*…`, threadTs, true)
  }

  if (command === '/cluster-refresh') {
    const { provider, error } = resolveProviderStrict(text)
    if (error) return jsonReply(`${error}. Usage: \`/cluster-refresh <cluster>\`\nClusters: \`aws\`, \`gcp\`, \`az\`, \`hostinger\`\nExample: \`/cluster-refresh hostinger\``, threadTs)
    const payload = { provider, response_url: responseUrl }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/cluster-refresh', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict}`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    const _msg = provider === 'hostinger'
      ? '🔄 Refreshing Hostinger kubeconfig + ArgoCD registration…'
      : '🔄 Refreshing lab sandbox credentials + tunnel…'
    return jsonReply(_msg, threadTs, true)
  }

  if (command === '/cluster-resume') {
    const provider = resolveProvider(text, '')
    if (!VALID_PROVIDERS.has(provider)) {
      reportRefusal(event, meta, command, 'usage', '', channelId)
      return jsonReply(CLUSTER_RESUME_USAGE, threadTs)
    }
    const payload = { provider, response_url: responseUrl, channel_id: channelId }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/cluster-resume', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict} — use /cluster-status to check progress`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    return jsonReply(`🔄 Resuming lab sandbox provision (${provider}) from last checkpoint…`, threadTs, true)
  }

  if (command === '/cleanup-stale-sandbox') {
    const cleanupText = (text || '').trim().toLowerCase()
    if (cleanupText && !['preview', 'confirm', 'apply'].includes(cleanupText)) {
      return jsonReply(CLEANUP_USAGE, threadTs)
    }
    const confirm = ['confirm', 'apply'].includes(cleanupText)
    event.waitUntil((async () => {
      const payload = { confirm, response_url: responseUrl, channel_id: p.get('channel_id') || '' }
      if (threadTs) payload.thread_ts = threadTs
      const { ok, conflict } = await relay('/api/v1/cleanup-stale-sandbox', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict}`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    return jsonReply(`🧹 ${confirm ? 'Applying' : 'Previewing'} stale ACG sandbox cleanup…`, threadTs, true)
  }

  if (command === '/k3dm') {
    const parsed = parseK3dm(text)
    if (parsed.error) return jsonReply(parsed.error, threadTs, true)
    const payload = { ...parsed.payload, slack_user_id: userId, response_url: responseUrl }
    if (threadTs) payload.thread_ts = threadTs
    if (channelId) payload.channel_id = channelId
    const isHelp = payload.target === 'help'
    event.waitUntil((async () => {
      const { ok, conflict, data } = await relay('/api/v1/make', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict}`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
      else if (isHelp && data && data.text) await postResponseUrl(responseUrl, data.text)
    })())
    return jsonReply(isHelp ? '📋 Fetching /k3dm targets…' : `📨 Request received for \`make ${payload.target}\`; validating…`, threadTs, true)
  }

  if (command === '/ask' || command === '/claude' || command === '/gemini' || command === '/codex') {
    const VALID_AGENTS = new Set(['claude', 'gemini', 'codex'])
    let agent, question
    if (command === '/ask') {
      const parts = text.split(/\s+/)
      agent = VALID_AGENTS.has(parts[0]) ? parts[0] : 'claude'
      question = VALID_AGENTS.has(parts[0]) ? parts.slice(1).join(' ').trim() : text
    } else {
      agent = command.slice(1)
      question = text
    }
    if (!question) return jsonReply(`Usage: ${command} <question>\nExample: ${command} investigate the latest failed check`, threadTs)
    const payload = { agent, question, response_url: responseUrl, channel_id: channelId }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/ask', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict}`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    return jsonReply(`🤖 Asking ${agent}…`, threadTs, true)
  }

  if (command === '/ask-docs') {
    if (!text || text === '--sources' || text === '-s') return jsonReply(ASK_DOCS_USAGE, threadTs)
    const payload = { question: text, response_url: responseUrl, channel_id: channelId }
    if (threadTs) payload.thread_ts = threadTs
    event.waitUntil((async () => {
      const { ok, conflict } = await relay('/api/v1/ask-docs', payload, meta)
      if (conflict) await postResponseUrl(responseUrl, `⚠️ ${conflict}`)
      else if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    return jsonReply('📚 Searching the docs…', threadTs, true)
  }

  if (command === '/papercut') {
    if (!text) return jsonReply(PAPERCUT_USAGE, threadTs, true)
    const result = await Promise.race([relay('/api/v1/papercut', { text: text.slice(0, 600) }, meta), new Promise(resolve => setTimeout(() => resolve({ ok: false }), PAPERCUT_REPLY_MS))])
    const recorded = result.ok && result.data && result.data.recorded === true
    return jsonReply(recorded ? 'papercut: recorded' : 'papercut: not confirmed', threadTs, true)
  }

  if (command === '/argocd-upgrade') {
    const parts = text.split(/\s+/).filter(Boolean)
    const confirm = parts.includes('confirm')
    const args = parts.filter(part => part !== 'confirm')
    const version = args[0] || ''
    const stage = args[1] || 'infra'
    if (!version) {
      reportRefusal(event, meta, command, 'usage', '', channelId)
      const threaded = threadOnlyReply(event, responseUrl, ARGOCD_UPGRADE_USAGE, threadTs)
      return threaded || jsonReply(ARGOCD_UPGRADE_USAGE, threadTs)
    }
    if (!['acg', 'infra'].includes(stage) || args.length > 2 || (stage === 'infra' && !confirm)) {
      const usage = `${ARGOCD_UPGRADE_USAGE}\nStage must be acg or infra; infra also requires confirm.`
      reportRefusal(event, meta, command, 'usage', '', channelId)
      const threaded = threadOnlyReply(event, responseUrl, usage, threadTs)
      return threaded || jsonReply(usage, threadTs)
    }
    event.waitUntil((async () => {
      const { ok } = await relay('/api/v1/argocd-upgrade',
        { chart_version: version, stage, confirm, response_url: responseUrl, channel_id: channelId }, meta)
      if (!ok) await postResponseUrl(responseUrl, '❌ Webhook unreachable — try again in a moment')
    })())
    return jsonReply(`⏳ Upgrading ArgoCD to chart ${version} on ${stage}…`, threadTs, true)
  }

  return jsonReply('Unhandled command', threadTs)
}
