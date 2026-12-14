import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import { createHmac, webcrypto } from 'node:crypto'

const source = readFileSync(new URL('../index.js', import.meta.url), 'utf8')
const token = 'd'.repeat(40)
const value = 'r2-0123abcd|0123456789abcdef'

function fakeKv() {
  const values = new Map()
  const puts = []
  let deleteError = null
  return {
    values, puts,
    async put(key, entry, opts) { values.set(key, entry); puts.push({ key, opts }) },
    async get(key) { return values.get(key) || null },
    async delete(key) { if (deleteError) throw deleteError; values.delete(key) },
    failDelete(error = new Error('delete failed')) { deleteError = error },
    async list({ prefix }) {
      return { keys: [...values.keys()].filter(key => key.startsWith(prefix)).map(name => ({ name })), list_complete: true }
    },
  }
}

function loadWorker(overrides = {}) {
  let listener
  const fetches = []
  const sandbox = {
    addEventListener(type, fn) { if (type === 'fetch') listener = fn },
    fetch: async (url, init) => { fetches.push({ url, init }); return new Response('{}', { status: 200 }) },
    crypto: webcrypto, TextEncoder, URL, URLSearchParams, Request, Response, Headers, console,
    SLACK_SIGNING_SECRET: 'test-signing-secret', WEBHOOK_URL: 'https://webhook.test', WEBHOOK_TOKEN: 'wt',
  }
  for (const [key, entry] of Object.entries(overrides)) if (entry !== undefined) sandbox[key] = entry
  vm.runInContext(source, vm.createContext(sandbox))
  return {
    fetches, kv: sandbox.APPROVALS_KV,
    async dispatch(request) {
      const ev = { request, waits: [], respondWith(promise) { this.resp = promise }, waitUntil(promise) { this.waits.push(promise) } }
      listener(ev)
      const response = await ev.resp
      await Promise.all(ev.waits)
      return response
    },
    async dispatchNow(request) {
      const ev = { request, waits: [], respondWith(promise) { this.resp = promise }, waitUntil(promise) { this.waits.push(promise) } }
      listener(ev)
      return { response: await ev.resp, waits: ev.waits }
    },
  }
}

function signed(path, body) {
  const ts = String(Math.floor(Date.now() / 1000))
  const signature = createHmac('sha256', 'test-signing-secret').update(`v0:${ts}:${body}`).digest('hex')
  return new Request(`https://relay.test${path}`, { method: 'POST', body, headers: {
    'X-Slack-Request-Timestamp': ts, 'X-Slack-Signature': `v0=${signature}`,
  } })
}

function signedJson(path, body) {
  const ts = String(Math.floor(Date.now() / 1000))
  const signature = createHmac('sha256', 'test-signing-secret').update(`v0:${ts}:${body}`).digest('hex')
  return new Request(`https://relay.test${path}`, { method: 'POST', body, headers: {
    'Content-Type': 'application/json',
    'X-Slack-Request-Timestamp': ts, 'X-Slack-Signature': `v0=${signature}`,
  } })
}

function interactivityBody(userId, actionId, actionValue) {
  return 'payload=' + encodeURIComponent(JSON.stringify({ type: 'block_actions', user: { id: userId },
    response_url: 'https://hooks.slack.test/resp', actions: [{ action_id: actionId, value: actionValue }] }))
}

test('drain requires an authorized bearer', async () => {
  const worker = loadWorker({ APPROVALS_KV: fakeKv(), APPROVAL_DRAIN_TOKEN: token })
  for (const auth of [undefined, 'Bearer wrong']) {
    const headers = auth ? { Authorization: auth } : {}
    assert.equal((await worker.dispatch(new Request('https://relay.test/hermes/approvals', { headers }))).status, 401)
  }
})

test('drain rejects short tokens and missing KV', async () => {
  let worker = loadWorker({ APPROVALS_KV: fakeKv(), APPROVAL_DRAIN_TOKEN: 'short' })
  assert.equal((await worker.dispatch(new Request('https://relay.test/hermes/approvals', { headers: { Authorization: 'Bearer short' } }))).status, 401)
  worker = loadWorker({ APPROVAL_DRAIN_TOKEN: token, APPROVALS_KV: undefined })
  assert.equal((await worker.dispatch(new Request('https://relay.test/hermes/approvals', { headers: { Authorization: `Bearer ${token}` } }))).status, 503)
})

test('drain requires a configured KV namespace', async () => {
  const worker = loadWorker({ APPROVAL_DRAIN_TOKEN: token, APPROVALS_KV: undefined })
  const response = await worker.dispatch(new Request('https://relay.test/hermes/approvals', { headers: { Authorization: `Bearer ${token}` } }))
  assert.equal(response.status, 503)
})

test('drain lists and deletes approvals', async () => {
  const kv = fakeKv()
  await kv.put('approval:r2-0123abcd', JSON.stringify({ approved_by: 'UAPPROVER1', approved_at: 1, nonce: '0123456789abcdef' }))
  await kv.put('reauth:UAPPROVER1', '1')
  const worker = loadWorker({ APPROVALS_KV: kv, APPROVAL_DRAIN_TOKEN: token })
  const headers = { Authorization: `Bearer ${token}` }
  const listed = await worker.dispatch(new Request('https://relay.test/hermes/approvals', { headers }))
  const items = await listed.json()
  assert.equal(listed.status, 200); assert.equal(items.length, 1); assert.equal(items[0].action_id, 'r2-0123abcd'); assert.equal(items[0].nonce, '0123456789abcdef')
  assert.equal((await worker.dispatch(new Request('https://relay.test/hermes/approvals/r2-0123abcd', { method: 'DELETE', headers }))).status, 204)
  assert.equal(await kv.get('approval:r2-0123abcd'), null)
  assert.equal((await worker.dispatch(new Request('https://relay.test/hermes/approvals/bad%2Fid', { method: 'DELETE', headers }))).status, 404)
})

test('interactivity rejects bad signatures without side effects', async () => {
  const kv = fakeKv(); const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1,UAPPROVER2', APPROVAL_DRAIN_TOKEN: token })
  const response = await worker.dispatch(new Request('https://relay.test/slack/interactivity', { method: 'POST', body: interactivityBody('UAPPROVER1', 'hermes_approve', value) }))
  assert.equal(response.status, 401); assert.equal(kv.puts.length, 0); assert.equal(worker.fetches.length, 0)
})

test('interactivity refusal replies preserve the card and say the decision was not recorded', async () => {
  const cases = [
    ['approvals-not-configured', () => loadWorker({ APPROVALS_KV: undefined, APPROVER_ALLOWLIST: 'UAPPROVER1' }), 'UAPPROVER1', 'not configured'],
    ['not-allowlisted', () => loadWorker({ APPROVALS_KV: fakeKv(), APPROVER_ALLOWLIST: 'UAPPROVER1' }), 'UOTHER', 'not authorized'],
    ['reauth-required', () => loadWorker({ APPROVALS_KV: fakeKv(), APPROVER_ALLOWLIST: 'UAPPROVER1' }), 'UAPPROVER1', 'hermes-auth'],
  ]
  for (const [name, createWorker, userId, reason] of cases) {
    for (const [actionId, decision] of [['hermes_approve', 'Approve'], ['hermes_deny', 'Deny']]) {
      const worker = createWorker()
      assert.equal((await worker.dispatch(signed('/slack/interactivity', interactivityBody(userId, actionId, value)))).status, 200, name)
      const calls = worker.fetches.filter(item => item.url === 'https://hooks.slack.test/resp')
      assert.equal(calls.length, 1, name)
      const call = calls[0]
      const reply = JSON.parse(call.init.body)
      assert.equal(reply.response_type, 'ephemeral', name)
      assert.equal(reply.replace_original, false, name)
      assert.match(reply.text, new RegExp(`Your ${decision} of r2-0123abcd was NOT recorded`), name)
      assert.match(reply.text, new RegExp(reason, 'i'), name)
      if (worker.kv) assert.equal(worker.kv.puts.length, 0, name)
    }
  }
})

test('happy approve stores an expiring approval and replaces the message', async () => {
  const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1')
  const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1,UAPPROVER2', APPROVAL_DRAIN_TOKEN: token })
  await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', value)))
  const approval = JSON.parse(await kv.get('approval:r2-0123abcd'))
  assert.equal(approval.nonce, '0123456789abcdef'); assert.equal(approval.approved_by, 'UAPPROVER1')
  assert.equal(kv.puts.at(-1).opts.expirationTtl, 3600)
  assert.match(worker.fetches[0].init.body, /replace_original.*true/); assert.match(worker.fetches[0].init.body, /approved by/)
})

test('deny dismisses without recording an approval', async () => {
  const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1')
  const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1,UAPPROVER2', APPROVAL_DRAIN_TOKEN: token })
  await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_deny', value)))
  assert.equal(await kv.get('approval:r2-0123abcd'), null)
  const reply = JSON.parse(worker.fetches[0].init.body)
  assert.equal(reply.replace_original, true)
  assert.match(reply.text, /r2-0123abcd denied by <@UAPPROVER1>/)
  assert.equal(await kv.get('reauth:UAPPROVER1'), null)
})

test('an approval uses the re-auth grant once', async () => {
  const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1')
  const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1', APPROVAL_DRAIN_TOKEN: token })
  await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', value)))
  assert.ok(await kv.get('approval:r2-0123abcd'))
  assert.equal(await kv.get('reauth:UAPPROVER1'), null)
  worker.fetches.length = 0
  await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_deny', value)))
  assert.equal(await kv.get('approval:r2-0123abcd') !== null, true)
  assert.equal(worker.fetches.filter(item => item.url === 'https://hooks.slack.test/resp').length, 1)
  assert.equal(JSON.parse(worker.fetches[0].init.body).replace_original, false)
})

test('refused clicks leave an existing re-auth grant untouched', async () => {
  for (const [userId, actionValue, allowlist, grantUserId] of [
    ['UNOTALLOWED', value, 'UAPPROVER1', 'UNOTALLOWED'],
    ['UAPPROVER1', 'malformed', 'UAPPROVER1', 'UAPPROVER1'],
  ]) {
    const kv = fakeKv(); await kv.put(`reauth:${grantUserId}`, '1')
    const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: allowlist })
    await worker.dispatch(signed('/slack/interactivity', interactivityBody(userId, 'hermes_approve', actionValue)))
    assert.equal(await kv.get(`reauth:${grantUserId}`), '1')
  }
  const missingReauth = fakeKv()
  const missingWorker = loadWorker({ APPROVALS_KV: missingReauth, APPROVER_ALLOWLIST: 'UAPPROVER1' })
  await missingWorker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', value)))
  assert.equal(await missingReauth.get('reauth:UAPPROVER1'), null)
  const unconfigured = loadWorker({ APPROVALS_KV: undefined, APPROVER_ALLOWLIST: 'UAPPROVER1' })
  await unconfigured.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', value)))
  assert.equal(unconfigured.fetches.length, 1)
  assert.match(JSON.parse(unconfigured.fetches[0].init.body).text, /not configured/i)
})

test('a failed re-auth deletion stores no approval and does not replace the card', async () => {
  const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1'); kv.failDelete()
  const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1' })
  await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', value)))
  assert.equal(await kv.get('approval:r2-0123abcd'), null)
  const replies = worker.fetches.filter(item => item.url === 'https://hooks.slack.test/resp')
  assert.equal(replies.length, 1)
  assert.equal(JSON.parse(replies[0].init.body).replace_original, false)
})

test('DELETE rejects encoded path separators', async () => {
  const worker = loadWorker({ APPROVALS_KV: fakeKv(), APPROVAL_DRAIN_TOKEN: token })
  const response = await worker.dispatch(new Request('https://relay.test/hermes/approvals/bad%2Fid', { method: 'DELETE', headers: { Authorization: `Bearer ${token}` } }))
  assert.equal(response.status, 404)
})

test('malformed interactivity values are ignored', async () => {
  for (const malformed of ['r2-0123abcd', 'rm -rf|0123456789abcdef']) {
    const kv = fakeKv(); const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1,UAPPROVER2', APPROVAL_DRAIN_TOKEN: token })
    assert.equal((await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', malformed)))).status, 200)
    assert.equal(kv.puts.length, 0); assert.equal(worker.fetches.length, 0)
  }
})

test('/hermes-auth grants allowlisted users a 10-minute one-decision re-auth', async () => {
  const kv = fakeKv(); const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1,UAPPROVER2', APPROVAL_DRAIN_TOKEN: token })
  const body = 'command=/hermes-auth&user_id=UAPPROVER1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  const reply = await response.text()
  assert.equal(kv.puts[0].opts.expirationTtl, 600)
  assert.match(reply, /10 minutes/)
  assert.match(reply, /next Approve or Deny/)
  const denied = await worker.dispatch(signed('/slack/commands', body.replace('UAPPROVER1', 'UOTHER')))
  assert.equal(kv.puts.length, 1); assert.match(await denied.text(), /not authorized/)
})

test('cluster-status still relays and events GET is missing', async () => {
  const worker = loadWorker({ APPROVALS_KV: fakeKv(), APPROVER_ALLOWLIST: 'UAPPROVER1,UAPPROVER2', APPROVAL_DRAIN_TOKEN: token })
  await worker.dispatch(signed('/slack/commands', 'command=/cluster-status&user_id=UAPPROVER1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster-status')
  assert.ok(call)
  assert.equal(JSON.parse(call.init.body).slack_user_id, 'UAPPROVER1')
  assert.equal((await worker.dispatch(new Request('https://relay.test/slack/events'))).status, 404)
})

test('/papercut relays the note cut to 600 characters with the signed user id and replies ephemerally without echo', async () => {
  let requestBody
  let requestRole
  let replyTimerScheduled = false
  let webhookCalls = 0
  const worker = loadWorker({
    setTimeout: fn => { replyTimerScheduled = true; return { callback: fn } },
    fetch: async (url, init) => {
      webhookCalls += 1
      if (String(url).includes('/api/v1/papercut')) {
        requestBody = JSON.parse(init.body)
        requestRole = new Headers(init.headers).get('X-K3DM-Role')
      }
      return new Response(JSON.stringify({ recorded: true }), { status: 200 })
    },
  })
  const canary = 'private-note-canary'
  const note = canary + 'x'.repeat(700 - canary.length)
  const body = 'command=/papercut&text=' + encodeURIComponent(note) + '&user_id=UADMIN1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  const reply = await response.json()
  assert.equal(requestBody.text.length, 600)
  assert.equal(requestBody.text, note.slice(0, 600))
  assert.equal(requestBody.slack_user_id, 'UADMIN1')
  assert.equal(requestRole, 'admin')
  assert.equal(reply.text, 'papercut: recorded')
  assert.equal(reply.response_type, 'ephemeral')
  assert.equal(JSON.stringify(reply).includes(canary), false)
  assert.equal('thread_ts' in reply, false)
  assert.equal(replyTimerScheduled, true)
  assert.equal(webhookCalls, 1)
  const empty = await worker.dispatch(signed('/slack/commands', 'command=/papercut&user_id=UADMIN1'))
  assert.equal((await empty.json()).text, 'Usage: /papercut <what snagged>')
  assert.equal(webhookCalls, 1)
})

test('/papercut says not confirmed when the webhook refuses, fails or hangs', async () => {
  for (const [status, payload] of [[403, { error: 'forbidden' }], [500, { error: 'failure' }], [200, { recorded: false }]]) {
    let timerFired = false
    let timerScheduled = false
    let webhookCalls = 0
    const worker = loadWorker({
      setTimeout: fn => { timerScheduled = true; return { callback: () => { timerFired = true; fn() } } },
      fetch: async () => { webhookCalls += 1; return new Response(JSON.stringify(payload), { status }) },
    })
    const response = await worker.dispatch(signed('/slack/commands', 'command=/papercut&text=private-note-canary&user_id=UADMIN1'))
    const reply = await response.json()
    assert.equal(reply.text, 'papercut: not confirmed')
    assert.equal(reply.response_type, 'ephemeral')
    assert.equal('thread_ts' in reply, false)
    assert.equal(JSON.stringify(reply).includes('private-note-canary'), false)
    assert.equal(timerFired, false)
    assert.equal(timerScheduled, true)
    assert.equal(webhookCalls, 1)
  }

  let recordedTimerFired = false
  let recordedCalls = 0
  const recorded = loadWorker({
    setTimeout: fn => ({ callback: () => { recordedTimerFired = true; fn() } }),
    fetch: async () => { recordedCalls += 1; return new Response('{"recorded":true}', { status: 200 }) },
  })
  const recordedResponse = await recorded.dispatch(signed('/slack/commands', 'command=/papercut&text=recorded-note-canary&user_id=UADMIN1'))
  const recordedReply = await recordedResponse.json()
  assert.equal(recordedReply.text, 'papercut: recorded')
  assert.equal(recordedReply.response_type, 'ephemeral')
  assert.equal('thread_ts' in recordedReply, false)
  assert.equal(JSON.stringify(recordedReply).includes('recorded-note-canary'), false)
  assert.equal(recordedTimerFired, false)
  assert.equal(recordedCalls, 1)

  let timerFired = false
  let webhookCalls = 0
  const hanging = loadWorker({
    setTimeout: fn => { timerFired = true; fn(); return 1 },
    fetch: async () => { webhookCalls += 1; return new Promise(() => {}) },
  })
  const dispatch = hanging.dispatch(signed('/slack/commands', 'command=/papercut&text=hanging-note-canary&user_id=UADMIN1'))
  const response = await Promise.race([
    dispatch,
    new Promise((_, reject) => setTimeout(() => reject(new Error('outer test deadline expired')), 1500)),
  ])
  const reply = await response.json()
  assert.equal(timerFired, true)
  assert.equal(reply.text, 'papercut: not confirmed')
  assert.equal(reply.response_type, 'ephemeral')
  assert.equal('thread_ts' in reply, false)
  assert.equal(JSON.stringify(reply).includes('hanging-note-canary'), false)
  assert.equal(webhookCalls, 1)
})

test('/cluster-refresh requires an explicit valid cluster while status keeps its default', async () => {
  const worker = loadWorker()
  for (const text of ['', 'not-a-cluster']) {
    const response = await worker.dispatch(signed('/slack/commands', `command=/cluster-refresh&text=${encodeURIComponent(text)}&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`))
    assert.match(await response.text(), /cluster-refresh <cluster>/)
    assert.equal(worker.fetches.length, 0)
  }
  await worker.dispatch(signed('/slack/commands', 'command=/cluster-refresh&text=hostinger&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'))
  assert.equal(worker.fetches.length, 1)
  assert.equal(JSON.parse(worker.fetches[0].init.body).provider, 'hostinger')
  const statusWorker = loadWorker()
  await statusWorker.dispatch(signed('/slack/commands', 'command=/cluster-status&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'))
  assert.equal(statusWorker.fetches.length, 1)
})

test('retired hostinger-status is rejected while cluster-status hostinger still relays', async () => {
  const retired = loadWorker()
  const rejected = await retired.dispatch(signed('/slack/commands', 'command=%2Fhostinger-status&user_id=UREADER&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'))
  assert.match(await rejected.text(), /Unknown command: \/hostinger-status/)
  assert.equal(retired.fetches.length, 0)

  const current = loadWorker()
  await current.dispatch(signed('/slack/commands', 'command=%2Fcluster-status&text=hostinger&user_id=UREADER&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'))
  assert.equal(current.fetches.length, 1)
  assert.equal(current.fetches[0].url, 'https://webhook.test/api/v1/cluster-status')
})

test('cluster-down forwards the signed Slack caller identity', async () => {
  const worker = loadWorker()
  await worker.dispatch(signed('/slack/commands', 'command=/cluster-down&text=aws&user_id=UDOWN&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster')
  assert.equal(JSON.parse(call.init.body).slack_user_id, 'UDOWN')
})

test('/ask, /ask-docs and cluster-status relay channel_id', async () => {
  for (const [command, endpoint, text] of [
    ['/ask', '/api/v1/ask', 'why is the cluster slow?'],
    ['/ask-docs', '/api/v1/ask-docs', 'how is retrieval evaluated?'],
  ]) {
    const worker = loadWorker()
    const body = `command=${encodeURIComponent(command)}&text=${encodeURIComponent(text)}&channel_id=CASK&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    await worker.dispatch(signed('/slack/commands', body))
    const call = worker.fetches.find(item => item.url === `https://webhook.test${endpoint}`)
    assert.equal(JSON.parse(call.init.body).channel_id, 'CASK')
  }
  const worker = loadWorker()
  await worker.dispatch(signed('/slack/commands', 'command=/cluster-status&channel_id=CSTATUS&user_id=UOP1'))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster-status')
  assert.equal(JSON.parse(call.init.body).channel_id, 'CSTATUS')
})

test('/ask-docs --sources without a question returns the updated usage', async () => {
  const worker = loadWorker()
  const response = await worker.dispatch(signed('/slack/commands', 'command=/ask-docs&text=--sources&user_id=UOP1'))
  assert.match(await response.text(), /Usage: \/ask-docs \[--sources\] <question>/)
  assert.equal(worker.fetches.length, 0)
})

test('GET /slack/events returns 404', async () => {
  const worker = loadWorker()
  assert.equal((await worker.dispatch(new Request('https://relay.test/slack/events'))).status, 404)
})

test('root JSON Slack Events are forwarded for shared slash-command URLs', async () => {
  const worker = loadWorker()
  const body = JSON.stringify({ type: 'url_verification', challenge: 'challenge' })
  const response = await worker.dispatch(signedJson('/', body))
  assert.equal(response.status, 200)
  assert.equal(worker.fetches[0].url, 'https://webhook.test/slack/events')
  assert.equal(worker.fetches[0].init.body, body)
})

test('Slack bot-echo event callbacks are acknowledged at the edge', async () => {
  const worker = loadWorker()
  const body = JSON.stringify({ type: 'event_callback', event: { type: 'message', bot_id: 'B1', text: 'echo' } })
  const response = await worker.dispatch(signedJson('/slack/events', body))
  assert.equal(response.status, 200)
  assert.equal(await response.text(), '{"ok":true}')
  assert.equal(worker.fetches.length, 0)
})

test('Slack message update event callbacks are acknowledged at the edge', async () => {
  const worker = loadWorker()
  const body = JSON.stringify({ type: 'event_callback', event: { type: 'message', subtype: 'message_changed' } })
  const response = await worker.dispatch(signedJson('/slack/events', body))
  assert.equal(response.status, 200)
  assert.equal(worker.fetches.length, 0)
})

const REFUSAL_URL = 'https://webhook.test/api/v1/slack-refusal'
const TABLE = JSON.parse(readFileSync(new URL('./lifecycle-table.json', import.meta.url), 'utf8'))
for (const row of TABLE.rows) row.text = row.text.replace(/<U\+([0-9A-F]{4})>/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))

async function slash(worker, command, text, userId = 'UOP1') {
  const body = `command=${encodeURIComponent(command)}&text=${encodeURIComponent(text)}&user_id=${userId}&user_name=john.doe&channel_id=CTEST1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
  const response = await worker.dispatch(signed('/slack/commands', body))
  return (await response.json()).text
}

function refusalReports(worker) {
  return worker.fetches.filter(item => item.url === REFUSAL_URL).map(item => ({ body: JSON.parse(item.init.body), headers: item.init.headers }))
}

test('the shared lifecycle table gives the Worker the outcome the table lists, and its texts are the Python texts', async () => {
  assert.ok(TABLE.rows.length >= 80)
  for (const row of TABLE.rows) {
    const worker = loadWorker()
    const reply = await slash(worker, row.command, row.text)
    const relayed = worker.fetches.filter(item => item.url === 'https://webhook.test/api/v1/cluster')
    const reports = refusalReports(worker)
    assert.equal(worker.fetches.length, 1, `${row.command} ${JSON.stringify(row.text)}`)
    let outcome
    if (relayed.length) {
      const payload = JSON.parse(relayed[0].init.body)
      assert.equal(payload.action, row.command === '/cluster-down' ? 'down' : 'up')
      outcome = `ok:${payload.provider}`
      assert.equal(reports.length, 0)
      assert.ok(!('dry_run' in payload))
    } else {
      assert.equal(reports.length, 1)
      const { reason, provider } = reports[0].body
      outcome = `refused:${reason}:${provider}`
      const key = reason === 'console-only' ? `console:${provider}` : (reason === 'usage' ? 'usage' : 'unavailable')
      const text = row.answer === 'preview' ? TABLE.preview_text : TABLE.texts[row.command][key]
      assert.equal(reply, key === 'usage' && row.answer !== 'preview' ? `no cluster named\n${text}` : text, `${row.command} ${JSON.stringify(row.text)}`)
    }
    assert.equal(outcome, row.js, `${row.command} ${JSON.stringify(row.text)}`)
  }
  assert.deepEqual(TABLE.rows.filter(row => row.js !== row.python).map(row => [row.command, row.text]),
    [['/cluster-down', 'azure'], ['/cluster-up', 'azure'], ['/cluster-up', '--trust-vault-ca']])
})

test('a refusal report carries only the fixed fields, the sender and the channel, never the typed text', async () => {
  const worker = loadWorker()
  await slash(worker, '/cluster-down', 'CANARY-lemon-42 hostinger', 'UREFUSED')
  assert.equal(worker.fetches.length, 1)
  const [{ body, headers }] = refusalReports(worker)
  assert.deepEqual(Object.keys(body).sort(), ['channel_id', 'command', 'provider', 'reason', 'slack_user_id'])
  assert.deepEqual(body, { command: '/cluster-down', reason: 'console-only', provider: 'hostinger', channel_id: 'CTEST1', slack_user_id: 'UREFUSED' })
  assert.ok(!JSON.stringify(worker.fetches[0]).includes('CANARY'))
  assert.equal(headers['X-K3DM-Source-Command'], '/cluster-down')
  assert.equal(headers['X-K3DM-Actor'], 'slack:john.doe:UREFUSED')
  const usage = loadWorker()
  await slash(usage, '/cluster-up', 'CANARY-lemon-42', 'UREFUSED')
  assert.deepEqual(refusalReports(usage)[0].body, { command: '/cluster-up', reason: 'usage', provider: '', channel_id: 'CTEST1', slack_user_id: 'UREFUSED' })
})

test('a refusal is still answered at once when the report cannot be delivered or an older webhook answers 404', async () => {
  for (const fetch of [async () => { throw new Error('webhook down') }, async () => new Response('{}', { status: 404 })]) {
    const worker = loadWorker({ fetch })
    assert.match(await slash(worker, '/cluster-down', 'hostinger'), /not available from Slack/)
    assert.match(await slash(worker, '/cluster-up', 'hostinger'), /not available from Slack/)
    assert.match(await slash(worker, '/cluster-resume', 'hostinger'), /Usage: \/cluster-resume/)
  }
})

test('cluster-resume refusals are reported; cluster-resume aws, cluster-refresh hostinger and cluster-status hostinger still relay', async () => {
  for (const text of ['hostinger', 'hub', '']) {
    const worker = loadWorker()
    assert.match(await slash(worker, '/cluster-resume', text), /Usage: \/cluster-resume/)
    assert.equal(worker.fetches.length, 1)
    assert.deepEqual(refusalReports(worker)[0].body, { command: '/cluster-resume', reason: 'usage', provider: '', channel_id: 'CTEST1', slack_user_id: 'UOP1' })
  }
  for (const [command, text, endpoint] of [
    ['/cluster-resume', 'aws', '/api/v1/cluster-resume'], ['/cluster-refresh', 'hostinger', '/api/v1/cluster-refresh'],
    ['/cluster-status', 'hostinger', '/api/v1/cluster-status'],
  ]) {
    const worker = loadWorker()
    await slash(worker, command, text)
    assert.deepEqual(worker.fetches.map(item => item.url), [`https://webhook.test${endpoint}`], command)
  }
})

test('a lifecycle refusal is answered at once while its report promise never settles', async () => {
  const hung = (url, init) => (String(url) === REFUSAL_URL ? new Promise(() => {}) : Promise.resolve(new Response('{}', { status: 200 })))
  for (const [command, text, pattern] of [
    ['/cluster-down', 'hostinger', /not available from Slack/], ['/cluster-up', 'aws dry-run', /dry-run word is not available/],
    ['/cluster-down', 'gcp dry', /dry-run word is not available/], ['/cluster-resume', 'hub', /Usage: \/cluster-resume/],
    ['/argocd-upgrade', '', /Usage: \/argocd-upgrade/],
  ]) {
    const worker = loadWorker({ fetch: hung })
    const body = `command=${encodeURIComponent(command)}&text=${encodeURIComponent(text)}&user_id=UOP1&channel_id=CTEST1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    const { response, waits } = await worker.dispatchNow(signed('/slack/commands', body))
    assert.match((await response.json()).text, pattern, command)
    assert.equal(waits.length, 1, 'the report is handed to waitUntil, not awaited')
    const settled = await Promise.race([Promise.all(waits).then(() => 'settled'), new Promise(resolve => setTimeout(() => resolve('pending'), 50))])
    assert.equal(settled, 'pending', 'positive control: the stub really never settles')
  }
})

test('no Worker request ever carries dry_run, and every dry word is refused with the console text', async () => {
  for (const command of ['/cluster-up', '/cluster-down']) {
    for (const text of ['aws dry', 'dry gcp', 'az --dry-run', 'aws dryrun', 'aws dry-run hostinger']) {
      const worker = loadWorker()
      const reply = await slash(worker, command, text)
      assert.ok(worker.fetches.every(item => !String(item.init.body).includes('dry_run')), `${command} ${text}`)
      assert.ok(worker.fetches.every(item => item.url === REFUSAL_URL), `${command} ${text}`)
      if (!text.includes('hostinger')) assert.equal(reply, TABLE.preview_text)
    }
  }
  const control = loadWorker()
  await slash(control, '/cluster-up', 'aws')
  assert.equal(control.fetches[0].url, 'https://webhook.test/api/v1/cluster')
})

test('argocd-upgrade refusals made by the Worker are reported and a valid upgrade carries the channel', async () => {
  for (const text of ['', '7.9.1 bogus', '7.9.1 infra', '7.9.1 acg extra confirm']) {
    const worker = loadWorker()
    await slash(worker, '/argocd-upgrade', text)
    assert.equal(worker.fetches.length, 1, text)
    assert.deepEqual(refusalReports(worker)[0].body, { command: '/argocd-upgrade', reason: 'usage', provider: '', channel_id: 'CTEST1', slack_user_id: 'UOP1' })
  }
  for (const text of ['7.9.1 acg', '7.9.1 infra confirm']) {
    const worker = loadWorker()
    await slash(worker, '/argocd-upgrade', text)
    assert.equal(worker.fetches.length, 1, text)
    assert.equal(worker.fetches[0].url, 'https://webhook.test/api/v1/argocd-upgrade')
    const body = JSON.parse(worker.fetches[0].init.body)
    assert.equal(body.channel_id, 'CTEST1')
    assert.equal(refusalReports(worker).length, 0)
  }
})

test('human Slack event callbacks are forwarded unchanged', async () => {
  const worker = loadWorker()
  const body = JSON.stringify({ type: 'event_callback', event: { type: 'message', user: 'U1', text: 'hello' } })
  const response = await worker.dispatch(signedJson('/slack/events', body))
  assert.equal(response.status, 200)
  assert.equal(worker.fetches.length, 1)
  assert.equal(worker.fetches[0].url, 'https://webhook.test/slack/events')
  assert.equal(worker.fetches[0].init.body, body)
})

test('cluster-up and cluster-down refuse to default to a cluster', async () => {
  for (const command of ['/cluster-up', '/cluster-down']) {
    const worker = loadWorker()
    const body = `command=${encodeURIComponent(command)}&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    const response = await worker.dispatch(signed('/slack/commands', body))
    assert.match(await response.text(), /no cluster named/)
    assert.deepEqual(worker.fetches.map(item => item.url), [REFUSAL_URL])
  }
})

test('an unrecognized cluster name never silently retargets the command', async () => {
  for (const [command, typo, expected] of [['/cluster-down', 'hostigner', /exactly one of `aws`, `gcp`, `az`/], ['/cluster-up', 'awz', /no cluster named/]]) {
    const worker = loadWorker()
    const body = `command=${encodeURIComponent(command)}&text=${typo}&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    const response = await worker.dispatch(signed('/slack/commands', body))
    assert.match(await response.text(), expected)
    assert.deepEqual(worker.fetches.map(item => item.url), [REFUSAL_URL])
  }
})

test('an explicit cluster still reaches /api/v1/cluster for both actions', async () => {
  for (const [command, text, action, provider] of [
    ['/cluster-up', 'aws', 'up', 'aws'],
    ['/cluster-down', 'azure', 'down', 'az'],
  ]) {
    const worker = loadWorker()
    const body = `command=${encodeURIComponent(command)}&text=${text}&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    await worker.dispatch(signed('/slack/commands', body))
    const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster')
    assert.ok(call, `${command} ${text} did not relay`)
    assert.equal(JSON.parse(call.init.body).action, action)
    assert.equal(JSON.parse(call.init.body).provider, provider)
  }
})

test('cluster up and down forward channel and optional thread context', async () => {
  for (const [command, action] of [['/cluster-up', 'up'], ['/cluster-down', 'down']]) {
    for (const threadTs of ['', '1700000000.000001']) {
      const worker = loadWorker()
      const body = `command=${encodeURIComponent(command)}&text=aws&channel_id=C123&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp${threadTs ? `&thread_ts=${threadTs}` : ''}`
      await worker.dispatch(signed('/slack/commands', body))
      const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster')
      assert.ok(call)
      assert.deepEqual(JSON.parse(call.init.body), {
        action, provider: 'aws', response_url: 'https://hooks.slack.test/resp', channel_id: 'C123',
        ...(threadTs ? { thread_ts: threadTs } : {}), slack_user_id: 'UOP1',
      })
    }
  }
})

test('cluster resume forwards channel and optional thread context', async () => {
  for (const threadTs of ['', '1700000000.000001']) {
    const worker = loadWorker()
    const body = `command=%2Fcluster-resume&text=aws&channel_id=C123&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp${threadTs ? `&thread_ts=${threadTs}` : ''}`
    await worker.dispatch(signed('/slack/commands', body))
    const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster-resume')
    assert.ok(call)
    assert.deepEqual(JSON.parse(call.init.body), {
      provider: 'aws', response_url: 'https://hooks.slack.test/resp', channel_id: 'C123',
      ...(threadTs ? { thread_ts: threadTs } : {}), slack_user_id: 'UOP1',
    })
  }
})

test('cluster status forwarded body is unchanged', async () => {
  const worker = loadWorker()
  const body = 'command=%2Fcluster-status&text=aws&channel_id=C123&thread_ts=1700000000.000001&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  await worker.dispatch(signed('/slack/commands', body))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster-status')
  assert.ok(call)
  assert.deepEqual(JSON.parse(call.init.body), {
    provider: 'aws', response_url: 'https://hooks.slack.test/resp', channel_id: 'C123',
    thread_ts: '1700000000.000001', slack_user_id: 'UOP1',
  })
})

test('read-only cluster commands keep their default provider', async () => {
  const worker = loadWorker()
  const body = 'command=%2Fcluster-status&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  await worker.dispatch(signed('/slack/commands', body))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cluster-status')
  assert.ok(call)
  assert.equal(JSON.parse(call.init.body).provider, 'hostinger')
})

test('/k3dm relays target, args, confirm and user id to /api/v1/make', async () => {
  const worker = loadWorker()
  const body = 'command=/k3dm&text=' + encodeURIComponent('fix-delete-pod APP=frontend NS=shopping-cart-apps confirm') +
    '&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  assert.match(await response.text(), /Request received.*validating/)
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/make')
  assert.ok(call)
  assert.deepEqual(JSON.parse(call.init.body), { target: 'fix-delete-pod', args: { APP: 'frontend', NS: 'shopping-cart-apps' },
    confirm: true, slack_user_id: 'UOP1', response_url: 'https://hooks.slack.test/resp' })
  assert.equal(call.init.headers['X-K3DM-Source-Command'], '/k3dm')
})

test('/k3dm preserves the originating Slack thread and channel', async () => {
  const worker = loadWorker()
  const body = 'command=/k3dm&text=test-all&thread_ts=1700000000.000001&channel_id=C123&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  await worker.dispatch(signed('/slack/commands', body))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/make')
  assert.equal(JSON.parse(call.init.body).thread_ts, '1700000000.000001')
  assert.equal(JSON.parse(call.init.body).channel_id, 'C123')
})

test('/k3dm rejects malformed arguments without relaying', async () => {
  const worker = loadWorker()
  const body = 'command=/k3dm&text=' + encodeURIComponent('fix-sync APP=$(id) extra') + '&user_id=UOP1'
  const response = await worker.dispatch(signed('/slack/commands', body))
  assert.match(await response.text(), /Usage: \/k3dm/)
  assert.equal(worker.fetches.length, 0)
})

async function k3dmArgs(text) {
  const worker = loadWorker()
  const body = 'command=/k3dm&text=' + encodeURIComponent(text) + '&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/make')
  return { text: await response.text(), payload: call && JSON.parse(call.init.body) }
}

test('/k3dm Q takes a multi-word query up to the end of the line', async () => {
  const { payload } = await k3dmArgs('find-similar-docs Q=mac scheduler cannot find tools')
  assert.deepEqual(payload.args, { Q: 'mac scheduler cannot find tools' })
  assert.equal(payload.confirm, false)
})

test('/k3dm Q stops at the next KEY=value', async () => {
  const { payload } = await k3dmArgs('find-similar-docs Q=stale node ip after restart K=10')
  assert.deepEqual(payload.args, { Q: 'stale node ip after restart', K: '10' })
})

test('/k3dm Q accepts quoted apostrophes and preserves exact text', async () => {
  const { payload } = await k3dmArgs('find-similar-docs Q="what\'s recent e2e-remote issues" K=5')
  assert.deepEqual(payload.args, { Q: "what's recent e2e-remote issues", K: '5' })
})

test('/k3dm rejects unterminated quotes before relaying', async () => {
  const { text, payload } = await k3dmArgs('find-similar-docs Q="unfinished question')
  assert.match(text, /unterminated quoted value/)
  assert.equal(payload, undefined)
})

test('/k3dm Q stops at confirm', async () => {
  const { payload } = await k3dmArgs('find-similar-docs Q=vault 403 on eso confirm')
  assert.deepEqual(payload.args, { Q: 'vault 403 on eso' })
  assert.equal(payload.confirm, true)
})

test('/k3dm bare words after confirm are rejected, not appended to Q', async () => {
  const { text, payload } = await k3dmArgs('find-similar-docs Q=vault confirm extra')
  assert.match(text, /Usage: \/k3dm/)
  assert.equal(payload, undefined)
})

test('/k3dm bare words after a non-free-text key are still rejected', async () => {
  const { text, payload } = await k3dmArgs('fix-status NS=monitoring extra words')
  assert.match(text, /Usage: \/k3dm/)
  assert.equal(payload, undefined)
})

test('/k3dm bare words before any key are still rejected', async () => {
  const { text, payload } = await k3dmArgs('find-similar-docs mac scheduler Q=tools')
  assert.match(text, /Usage: \/k3dm/)
  assert.equal(payload, undefined)
})

test('/k3dm Q passes metacharacters through for the webhook to reject', async () => {
  const { payload } = await k3dmArgs('find-similar-docs Q=foo; rm -rf /')
  assert.equal(payload.args.Q, 'foo; rm -rf /')
})

test('/k3dm Q longer than 256 characters is rejected', async () => {
  const { text, payload } = await k3dmArgs('find-similar-docs Q=' + Array(60).fill('word').join(' '))
  assert.match(text, /Usage: \/k3dm/)
  assert.equal(payload, undefined)
})

test('/k3dm with no text asks the webhook for help', async () => {
  const worker = loadWorker()
  await worker.dispatch(signed('/slack/commands', 'command=/k3dm&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/make')
  assert.equal(JSON.parse(call.init.body).target, 'help')
})

test('/cluster-diagnose <provider> with no verb asks for pods in all namespaces', async () => {
  const worker = loadWorker()
  const body = 'command=%2Fcluster-diagnose&text=aws&channel_id=CDIAG&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  await worker.dispatch(signed('/slack/commands', body))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/diagnostics')
  assert.ok(call)
  const payload = JSON.parse(call.init.body)
  assert.equal(payload.provider, 'aws')
  assert.equal(payload.action, 'get-pods-all')
  assert.equal(payload.namespace, undefined)
  assert.equal(payload.channel_id, 'CDIAG')
})

test('/cluster-diagnose help explains the request forms with examples', async () => {
  const worker = loadWorker()
  const body = 'command=%2Fcluster-diagnose&text=&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  const message = await response.text()
  assert.match(message, /Describe pod: \/cluster-diagnose hub pod <namespace> <pod>/)
  assert.match(message, /Applications: \/cluster-diagnose hub apps \| app <name> \| appsets/)
})

test('long Slack command help uses examples instead of dense grammar', async () => {
  const cases = [
    ['/cluster-up', '', /Name the cluster: `\/cluster-up <aws\|gcp\|az>`/],
    ['/cluster-resume', 'nope', /Example: \/cluster-resume aws/],
    ['/cleanup-stale-sandbox', 'later', /Usage: \/cleanup-stale-sandbox \[preview\|confirm\|apply\]/],
    ['/ask-docs', '--sources', /Examples: \/ask-docs/],
    ['/argocd-upgrade', '', /Examples: \/argocd-upgrade/],
  ]
  for (const [command, text, expected] of cases) {
    const worker = loadWorker()
    const body = `command=${encodeURIComponent(command)}&text=${encodeURIComponent(text)}&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp`
    const response = await worker.dispatch(signed('/slack/commands', body))
    assert.match(await response.text(), expected)
  }
})

test('/argocd-upgrade requires confirm for infra but not acg', async () => {
  const missing = loadWorker()
  const missingBody = 'command=/argocd-upgrade&text=7.9.1%20infra&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  assert.match(await (await missing.dispatch(signed('/slack/commands', missingBody))).text(), /infra also requires confirm/)
  assert.equal(missing.fetches.filter(item => item.url.includes('/api/v1/argocd-upgrade')).length, 0)

  const acg = loadWorker()
  const acgBody = 'command=/argocd-upgrade&text=7.9.1%20acg&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  await acg.dispatch(signed('/slack/commands', acgBody))
  const acgCall = acg.fetches.find(item => item.url.includes('/api/v1/argocd-upgrade'))
  assert.equal(JSON.parse(acgCall.init.body).confirm, false)

  const infra = loadWorker()
  const infraBody = 'command=/argocd-upgrade&text=7.9.1%20infra%20confirm&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  await infra.dispatch(signed('/slack/commands', infraBody))
  const infraCall = infra.fetches.find(item => item.url.includes('/api/v1/argocd-upgrade'))
  assert.equal(JSON.parse(infraCall.init.body).confirm, true)
})

test('/argocd-upgrade sends one thread-only usage response for invalid threaded input', async () => {
  const worker = loadWorker()
  const body = 'command=/argocd-upgrade&text=7.9.1%20infra&thread_ts=1700000000.000001&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  assert.equal(await response.text(), '')
  const replies = worker.fetches.filter(item => item.url === 'https://hooks.slack.test/resp')
  assert.equal(replies.length, 1)
  const payload = JSON.parse(replies[0].init.body)
  assert.equal(payload.thread_ts, '1700000000.000001')
  assert.match(payload.text, /infra also requires confirm/)
})

test('/cleanup-stale-sandbox preserves the originating thread timestamp', async () => {
  const worker = loadWorker()
  const body = 'command=%2Fcleanup-stale-sandbox&text=preview&thread_ts=1700000000.000001&channel_id=C123&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  assert.match(await response.text(), /Previewing stale ACG sandbox cleanup/)
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/cleanup-stale-sandbox')
  assert.ok(call)
  const payload = JSON.parse(call.init.body)
  assert.equal(payload.thread_ts, '1700000000.000001')
  assert.equal(payload.channel_id, 'C123')
  assert.equal(payload.confirm, false)
})

test('/cluster-diagnose with no text still returns usage without relaying', async () => {
  const worker = loadWorker()
  const body = 'command=%2Fcluster-diagnose&text=&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  const response = await worker.dispatch(signed('/slack/commands', body))
  assert.match(await response.text(), /Usage: \/cluster-diagnose/)
  assert.equal(worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/diagnostics'), undefined)
})

test('/cluster-diagnose accepts namespace pod order as describe-pod', async () => {
  const worker = loadWorker()
  const body = 'command=%2Fcluster-diagnose&text=hub%20platform-ops%20pod%20acg-expiry-check-29855580-ssvb&channel_id=CDIAG&user_id=UOP1&response_url=https%3A%2F%2Fhooks.slack.test%2Fresp'
  await worker.dispatch(signed('/slack/commands', body))
  const call = worker.fetches.find(item => item.url === 'https://webhook.test/api/v1/diagnostics')
  const payload = JSON.parse(call.init.body)
  assert.deepEqual(payload, {
    provider: 'hub',
    action: 'describe-pod',
    namespace: 'platform-ops',
    name: 'acg-expiry-check-29855580-ssvb',
    response_url: 'https://hooks.slack.test/resp',
    channel_id: 'CDIAG',
    slack_user_id: 'UOP1',
  })
})

test('d action id approval is stored and listed by drain', async () => {
  const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1')
  const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1', APPROVAL_DRAIN_TOKEN: token })
  const dValue = 'd1-0123abcd|0123456789abcdef'
  await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', dValue)))
  const stored = JSON.parse(await kv.get('approval:d1-0123abcd'))
  assert.equal(stored.nonce, '0123456789abcdef')
  assert.equal(kv.puts.at(-1).opts.expirationTtl, 3600)
  const listed = await worker.dispatch(new Request('https://relay.test/hermes/approvals', { headers: { Authorization: `Bearer ${token}` } }))
  assert.equal((await listed.json())[0].action_id, 'd1-0123abcd')
})

test('d action id rejects malformed, unauthorized and unauthenticated clicks', async () => {
  for (const malformed of ['0123abcd|0123456789abcdef', 'x1-0123abcd|0123456789abcdef', 'd1-0123ABCd|0123456789abcdef', 'd1-123abcd|0123456789abcdef', 'd1-0123abcdx|0123456789abcdef', 'd1-0123abcd-extra|0123456789abcdef']) {
    const kv = fakeKv(); const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1', APPROVAL_DRAIN_TOKEN: token })
    await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', malformed)))
    assert.equal(kv.puts.length, 0, malformed); assert.equal(worker.fetches.length, 0, malformed)
  }
  for (const [user, reauth] of [['UOTHER', true], ['UAPPROVER1', false]]) {
    const kv = fakeKv(); if (reauth) await kv.put('reauth:UAPPROVER1', '1')
    const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1', APPROVAL_DRAIN_TOKEN: token })
    await worker.dispatch(signed('/slack/interactivity', interactivityBody(user, 'hermes_approve', 'd1-0123abcd|0123456789abcdef')))
    assert.equal(await kv.get('approval:d1-0123abcd'), null)
  }
})

test('cloud request approve and deny decisions are stored and listed', async () => {
  for (const [action, decision, expected] of [
    ['hermes_approve', 'approve', /approved by <@UAPPROVER1> — the cloud bridge runs it on its next poll \(up to ~1 min\)/],
    ['hermes_deny', 'deny', /denied by <@UAPPROVER1> — it will not run/],
  ]) {
    const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1')
    const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1', APPROVAL_DRAIN_TOKEN: token })
    await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', action, 'c1-0123abcd|0123456789abcdef')))
    const stored = JSON.parse(await kv.get('approval:c1-0123abcd'))
    assert.equal(stored.decision, decision)
    assert.equal(stored.approved_by, 'UAPPROVER1')
    assert.equal(stored.nonce, '0123456789abcdef')
    assert.equal(kv.puts.at(-1).opts.expirationTtl, 3600)
    assert.match(JSON.parse(worker.fetches[0].init.body).text, expected)
    const listed = await worker.dispatch(new Request('https://relay.test/hermes/approvals', { headers: { Authorization: `Bearer ${token}` } }))
    assert.equal((await listed.json())[0].decision, decision)
  }
})

test('a second cloud request press is not recorded', async () => {
  const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1')
  const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1' })
  const press = () => signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', 'c1-0123abcd|0123456789abcdef'))
  await worker.dispatch(press())
  const count = kv.puts.length
  await kv.put('reauth:UAPPROVER1', '1')
  await worker.dispatch(press())
  assert.equal(kv.puts.length, count + 1) // only the re-auth fixture write
  assert.equal(JSON.parse(worker.fetches.at(-1).init.body).text, 'ℹ️ c1-0123abcd was already decided; this press was not recorded')
})

test('cloud request IDs reject other prefixes and shapes', async () => {
  for (const malformed of ['x1-0123abcd', 'c1-0123ABCD', 'c-0123abcd']) {
    const kv = fakeKv(); const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1' })
    await worker.dispatch(signed('/slack/interactivity', interactivityBody('UAPPROVER1', 'hermes_approve', `${malformed}|0123456789abcdef`)))
    assert.equal(await kv.get(`approval:${malformed}`), null)
    assert.equal(worker.fetches.length, 0)
  }
})

test('cloud request presses require allowlisting and re-authentication', async () => {
  for (const [user, authorized, reauth] of [['UOTHER', false, true], ['UAPPROVER1', true, false]]) {
    const kv = fakeKv(); if (reauth) await kv.put('reauth:UOTHER', '1')
    const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1' })
    await worker.dispatch(signed('/slack/interactivity', interactivityBody(user, 'hermes_deny', 'c1-0123abcd|0123456789abcdef')))
    assert.equal(await kv.get('approval:c1-0123abcd'), null)
    if (!authorized) assert.match(JSON.parse(worker.fetches[0].init.body).text, /you are not authorized to approve or deny cloud requests/)
  }
})

test('s dispatch approval and denial use dispatch wording and record the first decision', async () => {
  for (const [action, decision, expected] of [
    ['hermes_approve', 'approve', 'Approved — the dispatch runner picks it up on its next poll.'],
    ['hermes_deny', 'deny', 'Denied — nothing will run.'],
  ]) {
    const kv = fakeKv(); await kv.put('reauth:UAPPROVER1', '1')
    const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1' })
    const value = 's1-0123abcd|0123456789abcdef'
    const press = () => signed('/slack/interactivity', interactivityBody('UAPPROVER1', action, value))
    await worker.dispatch(press())
    assert.equal(JSON.parse(await kv.get('approval:s1-0123abcd')).decision, decision)
    assert.equal(JSON.parse(worker.fetches[0].init.body).text, expected)
    const count = kv.puts.length
    await kv.put('reauth:UAPPROVER1', '1')
    await worker.dispatch(press())
    assert.equal(kv.puts.length, count + 1)
    assert.match(JSON.parse(worker.fetches.at(-1).init.body).text, /already decided/)
  }
})

test('s dispatch clicks require channel re-auth and authorization wording', async () => {
  for (const [user, reauth, expected] of [
    ['UOTHER', true, 'You are not authorised to approve or deny agent dispatches.'],
    ['UAPPROVER1', false, 'Run /hermes-auth in the channel (slash commands do not work in threads), then press the button here again.'],
  ]) {
    const kv = fakeKv(); if (reauth) await kv.put('reauth:UOTHER', '1')
    const worker = loadWorker({ APPROVALS_KV: kv, APPROVER_ALLOWLIST: 'UAPPROVER1' })
    await worker.dispatch(signed('/slack/interactivity', interactivityBody(user, 'hermes_approve', 's1-0123abcd|0123456789abcdef')))
    assert.equal(await kv.get('approval:s1-0123abcd'), null)
    assert.equal(JSON.parse(worker.fetches[0].init.body).text, expected)
  }
})
