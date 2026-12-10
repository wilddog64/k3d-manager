# Draft: FSC regulatory clinic inquiry for the real-time stock app

**Status:** DRAFT — not sent; operator and the friend review, fill the placeholders, then send (operator, 2026-12-07:
"can you draft that option above first so we don't forget it")
**Parent:** `docs/plans/tw-stock-business-repo-bootstrap.md` (Commercial model section)
**Send to:** FSC FinTech regulatory clinic (金融監督管理委員會 金融科技監理門診), or a Taiwan securities lawyer
**Also ask:** TWSE / TPEx market-data office about real-time quote redistribution (question 5)

Placeholders in `<angle brackets>`; never paste account numbers, IDs or credentials.

## 中文版（送出用）

主旨：量化/看盤軟體之商業模式是否涉及證券投資顧問業務之諮詢

您好，我們是 `<姓名／公司名稱>`，正在開發一套台股即時行情軟體，想在決定商業模式前，確認是否需要證券投資顧問事業許可。

**軟體內容**
- 透過券商提供之行情 API（`<券商名稱>` QuoteCom）接收台股即時報價，以圖表與表格呈現。
- 目前規劃的功能：`<例：即時報價、K 線、成交量、法人買賣超>`。
- 是否產生買賣訊號或建議：`<目前無／未來可能提供技術指標警示／會提供買進賣出訊號>`。
- 不代客下單；若日後串接下單，委託一律由使用者本人逐筆確認送出。

**使用者**
- 目前僅供 `<客戶公司名稱>` 內部人員自行判斷交易使用，不對外銷售或推播給一般投資人。
- 未來 `<不排除／不打算>` 提供給其他使用者。

**我們考慮的三種收費方式**
1. 一次性買斷：交付原始碼，客戶自行維護。
2. 一次性買斷加年度維護合約（維護內容為錯誤修正、資安更新、版本升級）。
3. 授權制：按月或按年收取軟體使用授權費，原始碼由開發方保有。

**想請教的問題**
1. 僅提供即時行情與圖表、不含買賣訊號時，上述三種收費方式是否都不涉及證券投資顧問業務？
2. 若軟體含技術指標警示或買賣訊號，但只供單一客戶公司內部自行交易使用，是否需要許可？收費方式（買斷 vs. 月／年授權）是否影響判斷？
3. 若日後客戶公司將含訊號的功能提供給其他投資人並收費，許可義務在客戶公司、開發方，或兩者？
4. 2024 年修正之「證券投資顧問事業管理規則」自動化工具相關規定，是否適用於上述任何情境？
5. 對外提供即時行情（即使僅限客戶公司內部人員），是否需另與證交所／櫃買中心簽訂資訊傳輸或行情使用契約？

謝謝撥冗回覆。

`<聯絡方式>`

## English version (for the operator)

Subject: Does this quote/quant software's business model count as securities investment advisory business?

We are building Taiwan real-time stock quote software and want to confirm, before choosing a business model, whether a
securities investment advisory license is needed.

- **What it does:** receives real-time quotes through the broker's API (KGI QuoteCom) and shows charts and tables;
  planned features `<list>`; signals: `<none now / indicator alerts later / buy-sell signals>`. No order placement on
  anyone's behalf; any future orders are confirmed one by one by the user.
- **Users:** only staff of `<client company>` for their own trading decisions; not sold or pushed to the public;
  future use by others `<possible / not planned>`.
- **Pricing options:** (1) one-time buyout with source code, client maintains; (2) buyout plus a yearly maintenance
  contract; (3) monthly or yearly license, developer keeps the code.
- **Questions:** (1) quotes and charts only, no signals: does any of the three pricing models count as advisory
  business? (2) with indicator alerts or buy/sell signals for one client company's internal trading only: is a license
  needed, and does buyout vs subscription change the answer? (3) if the client later offers signal features to other
  investors for a fee: who needs the license, the client, the developer, or both? (4) do the 2024 automated-tool rules
  apply to any of these? (5) does showing real-time quotes, even internally, need a market-data agreement with
  TWSE/TPEx?

## Notes

- Fill in the signals line honestly: it decides the answer.
- Sending is outward-facing: the operator (and the friend) send it, not Claude.
- Record the answer in the parent stub's Commercial model section, with the date and who answered.
