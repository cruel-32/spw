// 결제 — "광고 없이 하기"(한 번 사면 그 계정은 토큰 무제한·광고 없음 = accounts.ad_free = 1)
//
//   Android 앱: Google Play 결제 (Play 정책상 앱 안 디지털 상품은 Play 결제만). 앱이 받은 구매 토큰을 서버가
//               Google Play Developer API 로 확인한 뒤 켠다 (가짜 토큰 방지). 확인 후 서버가 구매 승인(acknowledge)
//   PC·웹:      토스페이먼츠 결제창. 게임이 주문을 만들고 브라우저로 결제 페이지를 연다 → 결제 성공 페이지에서
//               서버가 토스 결제 승인 API 를 불러 금액·주문을 확인한 뒤 켠다
//
// 공개 (Caddy /api/*)
//   GET  /api/purchase/info                 가격·상품 이름·켜진 결제 수단
//   POST /api/purchase/web/start            (Bearer) 웹 결제 주문 만들기 → {url}
//   GET  /api/purchase/checkout?o=          결제 페이지 (토스 결제창 열기)
//   GET  /api/purchase/toss/success?...     토스가 돌아오는 곳 → 승인 → "게임으로 돌아가세요"
//   GET  /api/purchase/toss/fail?...        결제 취소·실패
//   POST /api/purchase/google {product_id, purchase_token}   (Bearer) Play 구매 확인 → 켬
//
// 환경 변수: TOSS_CLIENT_KEY, TOSS_SECRET_KEY (없으면 웹 결제 '준비 중'),
//           PLAY_SERVICE_ACCOUNT_JSON (없으면 Play 구매 확인 불가), PLAY_PACKAGE (기본 cloud.cloudish.spw)

import crypto from "node:crypto";
import { SignJWT, importPKCS8 } from "jose";

export const PRODUCT_ID = "remove_ads";                // Play Console 인앱 상품 ID (한 번 사는 상품)
export const PRODUCT_NAME = "Small Party World 광고 없이 하기";
const ORDER_TTL_MS = 60 * 60e3;                        // 웹 결제 주문은 1시간 안에 결제
const nowIso = () => new Date().toISOString();
const sha256 = (s) => crypto.createHash("sha256").update(s).digest("hex");
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

export function migrate(db) {
    db.exec(`
        CREATE TABLE IF NOT EXISTS purchases (
            id TEXT PRIMARY KEY,            -- 웹: 주문 번호 / Play: 'g:' + 구매 토큰 해시 (같은 구매를 두 계정이 못 씀)
            channel TEXT NOT NULL,          -- toss | google
            account_id INTEGER NOT NULL,
            product TEXT NOT NULL,
            amount INTEGER NOT NULL DEFAULT 0,
            status TEXT NOT NULL,           -- pending | done | failed
            ref TEXT NOT NULL DEFAULT '',   -- 토스 paymentKey / Play 주문 번호(orderId)
            created_at TEXT NOT NULL,
            done_at TEXT NOT NULL DEFAULT ''
        );
    `);
}

export function makePurchases({ db, env = {}, policy, accountByToken, audit, fetchImpl = fetch }) {
    const publicUrl = (env.PUBLIC_URL || "https://spw.cloudish.cloud").replace(/\/$/, "");
    const pkg = env.PLAY_PACKAGE || "cloud.cloudish.spw";
    const tossOn = () => !!(env.TOSS_CLIENT_KEY && env.TOSS_SECRET_KEY);
    const playOn = () => !!env.PLAY_SERVICE_ACCOUNT_JSON;
    const price = () => Math.max(100, parseInt(policy().price_krw, 10) || 3300);

    function bearer(req) {
        const h = String(req.headers.authorization || "");
        return h.startsWith("Bearer ") ? h.slice(7).trim() : "";
    }

    // 구매 완료 → 계정을 '구매함'으로 (이미 켜져 있으면 그대로)
    function grant(accountId, note, who) {
        const acc = db.prepare("SELECT * FROM accounts WHERE id = ?").get(accountId);
        if (!acc) return;
        if (!acc.ad_free) {
            db.prepare("UPDATE accounts SET ad_free = 1, ad_free_note = ?, paid_plays = 0 WHERE id = ?").run(note.slice(0, 200), accountId);
            audit(who, "ad_free_on", `${acc.public_id} ${note}`.slice(0, 200));
        }
    }

    // ---- Google Play: 서비스 계정으로 접근 토큰 → 구매 확인·승인
    let gToken = { at: 0, token: "" };
    async function googleAccessToken() {
        if (gToken.token && Date.now() - gToken.at < 50 * 60e3) return gToken.token;
        const sa = JSON.parse(env.PLAY_SERVICE_ACCOUNT_JSON);
        const key = await importPKCS8(String(sa.private_key).replace(/\\n/g, "\n"), "RS256");
        const now = Math.floor(Date.now() / 1000);
        const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/androidpublisher" })
            .setProtectedHeader({ alg: "RS256", typ: "JWT" }).setIssuer(sa.client_email)
            .setAudience("https://oauth2.googleapis.com/token").setIssuedAt(now).setExpirationTime(now + 3600).sign(key);
        const r = await fetchImpl("https://oauth2.googleapis.com/token", {
            method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
            body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
        });
        const d = await r.json();
        if (!d.access_token) throw new Error("google token: " + (d.error || r.status));
        gToken = { at: Date.now(), token: d.access_token };
        return d.access_token;
    }

    async function verifyGoogle(acc, productId, purchaseToken) {
        if (productId !== PRODUCT_ID) return { ok: false, error: "알 수 없는 상품이에요" };
        if (!playOn()) return { ok: false, error: "결제 확인 준비 중이에요" };
        const id = "g:" + sha256(purchaseToken);
        const prev = db.prepare("SELECT * FROM purchases WHERE id = ?").get(id);
        if (prev && prev.account_id !== acc.id) return { ok: false, error: "다른 계정에서 쓴 구매예요" };
        const base = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(pkg)}/purchases/products/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(purchaseToken)}`;
        const at = await googleAccessToken();
        const r = await fetchImpl(base, { headers: { Authorization: `Bearer ${at}` } });
        const d = await r.json().catch(() => ({}));
        if (!r.ok) {
            console.error("[purchase] google", r.status, JSON.stringify(d).slice(0, 300));
            return { ok: false, error: "구매를 확인하지 못했어요" };
        }
        if (Number(d.purchaseState) !== 0) return { ok: false, error: d.purchaseState === 2 ? "결제가 아직 끝나지 않았어요" : "취소된 구매예요" };
        if (prev) {
            if (prev.status !== "done") db.prepare("UPDATE purchases SET status = 'done', done_at = ? WHERE id = ?").run(nowIso(), id);
        } else {
            db.prepare("INSERT INTO purchases (id, channel, account_id, product, amount, status, ref, created_at, done_at) VALUES (?, 'google', ?, ?, 0, 'done', ?, ?, ?)")
                .run(id, acc.id, productId, String(d.orderId || ""), nowIso(), nowIso());
        }
        grant(acc.id, `Google Play ${d.orderId || ""} ${nowIso().slice(0, 10)}`, "(Google Play)");
        if (Number(d.acknowledgementState) !== 1) {     // 3일 안에 승인하지 않으면 Google 이 자동 환불
            const a = await fetchImpl(base + ":acknowledge", { method: "POST", headers: { Authorization: `Bearer ${at}`, "Content-Type": "application/json" }, body: "{}" });
            if (!a.ok) console.error("[purchase] acknowledge", a.status, (await a.text().catch(() => "")).slice(0, 200));
        }
        return { ok: true };
    }

    // ---- 토스페이먼츠: 결제 승인 (금액은 우리 주문의 금액과 같아야 함)
    async function confirmToss(orderId, paymentKey, amount) {
        const o = db.prepare("SELECT * FROM purchases WHERE id = ? AND channel = 'toss'").get(orderId);
        if (!o) return { ok: false, error: "없는 주문이에요" };
        if (o.status === "done") return { ok: true };
        if (Number(amount) !== o.amount) return { ok: false, error: "결제 금액이 맞지 않아요" };
        if (Date.parse(o.created_at) + ORDER_TTL_MS < Date.now()) return { ok: false, error: "주문 시간이 지났어요. 게임에서 다시 시작해 주세요" };
        const r = await fetchImpl("https://api.tosspayments.com/v1/payments/confirm", {
            method: "POST",
            headers: { Authorization: "Basic " + Buffer.from(env.TOSS_SECRET_KEY + ":").toString("base64"), "Content-Type": "application/json", "Idempotency-Key": orderId },
            body: JSON.stringify({ paymentKey, orderId, amount: o.amount }),
        });
        const d = await r.json().catch(() => ({}));
        if (!r.ok || d.status !== "DONE") {
            console.error("[purchase] toss", r.status, d.code || "", d.message || "");
            db.prepare("UPDATE purchases SET status = 'failed', ref = ? WHERE id = ?").run(String(paymentKey).slice(0, 200), orderId);
            return { ok: false, error: d.message || "결제를 승인하지 못했어요" };
        }
        db.prepare("UPDATE purchases SET status = 'done', ref = ?, done_at = ? WHERE id = ?").run(String(paymentKey).slice(0, 200), nowIso(), orderId);
        grant(o.account_id, `토스 ${orderId} ${nowIso().slice(0, 10)}`, "(웹 결제)");
        return { ok: true };
    }

    // ---- 화면
    const shell = (title, body, script = "") => `<!doctype html><html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title><style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#fff7e8;color:#1d3557;font-family:system-ui,"Apple SD Gothic Neo","Malgun Gothic",sans-serif}
.c{background:#fffdf6;border:3px solid #1d3557;border-radius:20px;box-shadow:6px 6px 0 rgba(29,53,87,.18);padding:28px 30px;max-width:380px;text-align:center}
h1{font-size:24px;margin:0 0 10px}p{margin:0 0 8px;line-height:1.6}.ok{color:#2a9d8f}.bad{color:#e63946}.m{color:#6b7891;font-size:14px}
.price{font-size:34px;font-weight:800;margin:14px 0}button{font:inherit;font-weight:700;font-size:18px;border:0;border-radius:14px;padding:14px 26px;background:#2a9d8f;color:#fff;cursor:pointer;width:100%}
button:disabled{opacity:.5}ul{text-align:left;padding-left:20px;margin:10px 0 14px;line-height:1.7}</style></head><body><div class="c">${body}</div>${script}</body></html>`;
    const done = (title, text, ok) => shell(title, `<h1 class="${ok ? "ok" : "bad"}">${esc(title)}</h1><p>${text}</p>`);

    function sendHtml(res, status, html) {
        res.writeHead(status, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" });
        res.end(html);
    }

    function checkoutPage(o, acc) {
        const won = o.amount.toLocaleString("ko-KR");
        const body = `<h1>광고 없이 하기</h1>
<p class="m">계정 번호 ${esc(acc.public_id)}</p>
<div class="price">${won}원</div>
<ul><li>이 계정은 앞으로 광고가 나오지 않아요</li><li>토큰 없이 무제한으로 플레이해요</li><li>한 번만 사면 모바일·PC·웹 모두 적용돼요</li></ul>
<button id="pay">결제하기</button><p class="m" id="msg" style="margin-top:12px"></p>
<p class="m"><b>결제 후 한 판이라도 시작하면 환불되지 않아요.</b> 7일 안에 한 판도 안 했다면 전액 환불해 드려요.</p>
<p class="m">결제 후 게임으로 돌아가면 바로 적용돼요.<br><a href="/refund/" target="_blank">환불 정책</a> · <a href="/terms/" target="_blank">이용약관</a> · 문의 cshee8508@gmail.com</p>`;
        const cfg = JSON.stringify({ ck: env.TOSS_CLIENT_KEY, customerKey: "spw_" + acc.public_id, orderId: o.id, amount: o.amount, orderName: PRODUCT_NAME,
            successUrl: `${publicUrl}/api/purchase/toss/success`, failUrl: `${publicUrl}/api/purchase/toss/fail` }).replace(/</g, "\\u003c");
        const script = `<script src="https://js.tosspayments.com/v2/standard"></script><script>
var C=${cfg};var b=document.getElementById("pay"),m=document.getElementById("msg");
b.onclick=async function(){b.disabled=true;m.textContent="";try{var tp=TossPayments(C.ck);var p=tp.payment({customerKey:C.customerKey});
await p.requestPayment({method:"CARD",amount:{currency:"KRW",value:C.amount},orderId:C.orderId,orderName:C.orderName,successUrl:C.successUrl,failUrl:C.failUrl});}
catch(e){m.textContent=(e&&e.message)||"결제창을 열지 못했어요";b.disabled=false;}};</script>`;
        return shell("광고 없이 하기", body, script);
    }

    // ---- 라우팅 (처리하면 true)
    async function handlePublic(req, res, url, { json, readJson }) {
        const p = url.pathname, m = req.method;
        if (!p.startsWith("/api/purchase/")) return false;
        if (p === "/api/purchase/info" && m === "GET") {
            return json(res, 200, { price_krw: price(), product_id: PRODUCT_ID, product_name: PRODUCT_NAME, web: tossOn(), google: playOn() }, true), true;
        }
        if (p === "/api/purchase/web/start" && m === "POST") {
            const acc = accountByToken(bearer(req));
            if (!acc) return json(res, 401, { error: "로그인이 필요해요" }, true), true;
            if (acc.ad_free) return json(res, 409, { error: "이미 구매한 계정이에요" }, true), true;
            if (!tossOn()) return json(res, 503, { error: "웹 결제는 준비 중이에요" }, true), true;
            db.prepare("DELETE FROM purchases WHERE channel = 'toss' AND status = 'pending' AND created_at < ?").run(new Date(Date.now() - 7 * 864e5).toISOString());
            const id = "spw" + Date.now().toString(36) + crypto.randomBytes(6).toString("hex");      // 토스 주문 번호: 6~64자 영문·숫자
            db.prepare("INSERT INTO purchases (id, channel, account_id, product, amount, status, created_at) VALUES (?, 'toss', ?, ?, ?, 'pending', ?)")
                .run(id, acc.id, PRODUCT_ID, price(), nowIso());
            return json(res, 200, { url: `${publicUrl}/api/purchase/checkout?o=${id}`, amount: price() }, true), true;
        }
        if (p === "/api/purchase/checkout" && m === "GET") {
            const o = db.prepare("SELECT * FROM purchases WHERE id = ? AND channel = 'toss'").get(url.searchParams.get("o") || "");
            const acc = o && db.prepare("SELECT * FROM accounts WHERE id = ?").get(o.account_id);
            if (!o || !acc) return sendHtml(res, 404, done("주문을 찾지 못했어요", "게임에서 다시 눌러 주세요.", false)), true;
            if (o.status === "done" || acc.ad_free) return sendHtml(res, 200, done("이미 구매했어요", "게임으로 돌아가 주세요.", true)), true;
            if (!tossOn()) return sendHtml(res, 503, done("준비 중이에요", "웹 결제를 준비하고 있어요.", false)), true;
            return sendHtml(res, 200, checkoutPage(o, acc)), true;
        }
        if (p === "/api/purchase/toss/success" && m === "GET") {
            const q = url.searchParams;
            const r = tossOn() ? await confirmToss(q.get("orderId") || "", q.get("paymentKey") || "", q.get("amount") || "").catch((e) => {
                console.error("[purchase] toss confirm", e.message);
                return { ok: false, error: "결제를 확인하지 못했어요" };
            }) : { ok: false, error: "웹 결제는 준비 중이에요" };
            return sendHtml(res, 200, r.ok ? done("결제 완료!", "고마워요! 이제 광고 없이 마음껏 즐겨요.<br>게임으로 돌아가 주세요.", true)
                : done("결제 실패", esc(r.error) + "<br>돈이 빠져나갔다면 문의해 주세요: cshee8508@gmail.com", false)), true;
        }
        if (p === "/api/purchase/toss/fail" && m === "GET") {
            const msg = url.searchParams.get("message") || "결제를 취소했어요";
            return sendHtml(res, 200, done("결제하지 않았어요", esc(msg) + "<br>게임으로 돌아가 주세요.", false)), true;
        }
        if (p === "/api/purchase/google" && m === "POST") {
            const acc = accountByToken(bearer(req));
            if (!acc) return json(res, 401, { error: "로그인이 필요해요" }, true), true;
            const b = await readJson(req);
            const r = await verifyGoogle(acc, String(b.product_id || ""), String(b.purchase_token || "")).catch((e) => {
                console.error("[purchase] google verify", e.message);
                return { ok: false, error: "구매를 확인하지 못했어요" };
            });
            return json(res, r.ok ? 200 : 400, r, true), true;
        }
        return false;
    }

    // 결제 기록은 전자상거래법에 따라 5년 보관 후 파기 (개인정보처리방침). 끝나지 않은 웹 주문은 7일
    function purge(now = Date.now()) {
        db.prepare("DELETE FROM purchases WHERE created_at < ?").run(new Date(now - 5 * 365 * 864e5).toISOString());
        db.prepare("DELETE FROM purchases WHERE status = 'pending' AND created_at < ?").run(new Date(now - 7 * 864e5).toISOString());
    }

    return { handlePublic, verifyGoogle, confirmToss, price, purge };
}
