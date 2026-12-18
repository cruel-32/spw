// node --test test.mjs — 구글 검증 대신 가짜 검증기로 관리 API 흐름을 확인
import test from "node:test";
import assert from "node:assert/strict";
import http from "node:http";
import { openDb, createApp, compareVersion } from "./server.mjs";

const fakeVerify = async (cred) => {
    if (cred.startsWith("ok:")) return { email: cred.slice(3), email_verified: true };
    throw new Error("bad");
};

async function withServer(fn) {
    const db = openDb(":memory:");
    const srv = http.createServer(createApp({ db, clientId: "", ownerEmails: ["Owner@Gmail.com"], verifyGoogle: fakeVerify, secureCookie: false }));
    await new Promise((r) => srv.listen(0, r));
    const base = `http://127.0.0.1:${srv.address().port}`;
    let cookie = "";
    const call = async (method, path, body, extra = {}) => {
        const r = await fetch(base + path, {
            method, body: body === undefined ? undefined : JSON.stringify(body),
            headers: { "Content-Type": "application/json", "X-SPW-Admin": "1", cookie, ...extra },
        });
        const sc = r.headers.get("set-cookie");
        if (sc) cookie = sc.split(";")[0];
        return { status: r.status, data: await r.json().catch(() => ({})), headers: r.headers };
    };
    try { await fn(call); } finally { srv.close(); }
}

test("버전 비교", () => {
    assert.equal(compareVersion("0.2.10", "0.2.9"), 1);
    assert.equal(compareVersion("0.2", "0.2.0"), 0);
    assert.equal(compareVersion("0.1.9", "0.2.0"), -1);
});

test("로그인·권한·공지·점검", async () => {
    await withServer(async (call) => {
        assert.equal((await call("GET", "/admin/api/me")).status, 401);
        assert.equal((await call("POST", "/admin/api/login", { credential: "bad" })).status, 401);
        assert.equal((await call("POST", "/admin/api/login", { credential: "ok:stranger@gmail.com" })).status, 403);
        // 다른 사이트에서 온 요청(헤더 없음)은 거절
        assert.equal((await call("POST", "/admin/api/login", { credential: "ok:owner@gmail.com" }, { "X-SPW-Admin": "" })).status, 403);
        const login = await call("POST", "/admin/api/login", { credential: "ok:owner@gmail.com" });
        assert.equal(login.status, 200);
        assert.match(login.headers.get("set-cookie"), /HttpOnly; SameSite=Strict/);
        assert.equal((await call("GET", "/admin/api/me")).data.email, "owner@gmail.com");

        // 공지 작성 → 공개 API 필터
        await call("POST", "/admin/api/notices", { kind: "banner", title: "점검 안내", body: "22시", platforms: ["pc"] });
        await call("POST", "/admin/api/notices", { kind: "notice", title: "모두에게" });
        await call("POST", "/admin/api/notices", { kind: "notice", title: "임시", published: false });
        await call("POST", "/admin/api/notices", { kind: "notice", title: "미래", starts_at: new Date(Date.now() + 864e5).toISOString() });
        await call("POST", "/admin/api/notices", { kind: "patch", title: "구버전용", max_version: "0.1.9" });
        assert.equal((await call("POST", "/admin/api/notices", { kind: "zzz", title: "x" })).status, 400);
        let pub = await call("GET", "/api/notices?platform=android&version=0.2.0");
        assert.deepEqual(pub.data.notices.map((n) => n.title), ["모두에게"]);
        assert.equal(pub.headers.get("access-control-allow-origin"), "*");
        pub = await call("GET", "/api/notices?platform=pc&version=0.1.0");
        assert.deepEqual(pub.data.notices.map((n) => n.title).sort(), ["구버전용", "모두에게", "점검 안내"].sort());

        // 수정·삭제
        const list = (await call("GET", "/admin/api/notices")).data.notices;
        const id = list.find((n) => n.title === "모두에게").id;
        assert.equal((await call("PUT", `/admin/api/notices/${id}`, { kind: "notice", title: "바뀐 제목", pinned: true })).status, 200);
        assert.equal((await call("DELETE", `/admin/api/notices/${id}`)).status, 200);
        assert.equal((await call("DELETE", `/admin/api/notices/${id}`)).status, 404);

        // 점검 모드
        await call("PUT", "/admin/api/maintenance", { on: true, message: "점검 중" });
        assert.deepEqual((await call("GET", "/api/status")).data.maintenance, { on: true, message: "점검 중" });

        // 관리자 추가·삭제, 서버 설정 계정은 못 지움
        assert.equal((await call("POST", "/admin/api/admins", { email: "friend@gmail.com" })).status, 200);
        assert.equal((await call("DELETE", "/admin/api/admins/owner%40gmail.com")).status, 400);
        assert.equal((await call("DELETE", "/admin/api/admins/friend%40gmail.com")).status, 200);
        assert.ok((await call("GET", "/admin/api/audit")).data.audit.length > 5);

        // 로그아웃 후 접근 불가
        await call("POST", "/admin/api/logout");
        assert.equal((await call("GET", "/admin/api/notices")).status, 401);
    });
});

test("자기 자신은 지울 수 없음", async () => {
    await withServer(async (call) => {
        await call("POST", "/admin/api/login", { credential: "ok:owner@gmail.com" });
        await call("POST", "/admin/api/admins", { email: "b@x.com" });
        // b 로 로그인
        const b = await call("POST", "/admin/api/login", { credential: "ok:b@x.com" });
        assert.equal(b.status, 200);
        assert.equal((await call("GET", "/admin/api/me")).data.email, "b@x.com");
        // b 세션으로 자기 자신 삭제는 불가
        assert.equal((await call("DELETE", "/admin/api/admins/b%40x.com")).status, 400);
    });
});

test("신고·제재·금칙어 (게임 서버 전용 주소 포함)", async () => {
    await withServer(async (call) => {
        const dev = (s) => s.padEnd(16, "x");
        // 게임 서버 → 신고 접수 (로그인 없이), 프록시를 거친 요청은 거절
        const rep = { reporter: { nick: "철수", device: dev("aaaa") }, target: { nick: "나쁜애", device: dev("bbbb") }, room: "방1", reason: "abuse", detail: "욕함",
            chat: [{ t: "2026-11-27T00:00:00Z", nick: "나쁜애", text: "욕설" }] };
        assert.equal((await call("POST", "/internal/reports", rep, { "X-Forwarded-For": "1.2.3.4" })).status, 404);
        const r1 = await call("POST", "/internal/reports", rep);
        assert.equal(r1.status, 200);
        const r2 = await call("POST", "/internal/reports", rep);
        assert.equal(r2.data.duplicate, true);               // 10분 안 같은 신고는 하나로
        // 관리자 로그인 전엔 볼 수 없음
        assert.equal((await call("GET", "/admin/api/reports")).status, 401);
        await call("POST", "/admin/api/login", { credential: "ok:owner@gmail.com" });
        let list = await call("GET", "/admin/api/reports");
        assert.equal(list.data.reports.length, 1);
        assert.equal(list.data.reports[0].chat[0].text, "욕설");
        // 제재 → 게임 서버 목록에 보이고, 신고는 처리됨
        const s = await call("POST", "/admin/api/sanctions", { device: dev("bbbb"), nick: "나쁜애", kind: "mute", hours: 24, reason: "욕설", report_id: list.data.reports[0].id });
        assert.equal(s.status, 200);
        assert.equal((await call("POST", "/admin/api/sanctions", { device: "x", kind: "ban" })).status, 400);
        let mod = await call("GET", "/internal/moderation");
        assert.deepEqual(mod.data.sanctions.map((x) => [x.device, x.kind]), [[dev("bbbb"), "mute"]]);
        assert.equal((await call("GET", "/admin/api/reports?status=open")).data.reports.length, 0);
        // 제재 해제
        assert.equal((await call("DELETE", "/admin/api/sanctions/" + s.data.id)).status, 200);
        mod = await call("GET", "/internal/moderation");
        assert.equal(mod.data.sanctions.length, 0);
        // 금칙어
        await call("POST", "/admin/api/words", { word: " 나 쁜말 " });
        assert.equal((await call("POST", "/admin/api/words", { word: "a" })).status, 400);
        mod = await call("GET", "/internal/moderation");
        assert.deepEqual(mod.data.words, ["나쁜말"]);
        await call("DELETE", "/admin/api/words/" + encodeURIComponent("나쁜말"));
        assert.deepEqual((await call("GET", "/internal/moderation")).data.words, []);
    });
});

test("30일 지난 신고 삭제", async () => {
    const db = openDb(":memory:");
    const app = createApp({ db, clientId: "", ownerEmails: [], verifyGoogle: async () => ({}) });
    const old = new Date(Date.now() - 31 * 864e5).toISOString();
    db.prepare("INSERT INTO reports (created_at, reporter_nick, target_nick, reason) VALUES (?, 'a', 'b', 'abuse')").run(old);
    db.prepare("INSERT INTO reports (created_at, reporter_nick, target_nick, reason) VALUES (?, 'a', 'c', 'abuse')").run(new Date().toISOString());
    assert.equal(app.purgeOld(), 1);
    assert.equal(db.prepare("SELECT COUNT(*) AS n FROM reports").get().n, 1);
});

test("소셜 로그인 → 계정·토큰·광고 보상·계정 삭제", async () => {
    const crypto = await import("node:crypto");
    const { privateKey, publicKey } = crypto.generateKeyPairSync("ec", { namedCurve: "prime256v1" });
    const ssvKeys = { "42": publicKey.export({ type: "spki", format: "pem" }) };
    const providers = {
        google: { authorizeUrl: (s) => "https://fake-google/auth?state=" + s.id, exchange: async (q) => "sub-" + q.code, clientId: "web-client",
            verifyIdToken: async (t) => { const [k, sub, nonce] = t.split("|"); if (k !== "idtok") throw new Error("bad"); return { sub: "sub-" + sub, nonce }; } },
        apple: { authorizeUrl: (s) => "https://fake-apple/auth?state=" + s.id, exchange: async (q) => "a-" + q.code },
    };
    const db = openDb(":memory:");
    const srv = http.createServer(createApp({ db, clientId: "", ownerEmails: ["owner@gmail.com"], verifyGoogle: fakeVerify, secureCookie: false, providers, ssvKeys }));
    await new Promise((r) => srv.listen(0, r));
    const base = `http://127.0.0.1:${srv.address().port}`;
    const req = async (method, path, body, headers = {}) => {
        const r = await fetch(base + path, { method, redirect: "manual", body: body === undefined ? undefined : (typeof body === "string" ? body : JSON.stringify(body)),
            headers: { "Content-Type": "application/json", ...headers } });
        return { status: r.status, headers: r.headers, data: await r.text().then((t) => { try { return JSON.parse(t); } catch { return t; } }) };
    };
    async function login(provider, code) {
        const st = await req("POST", "/api/auth/start", { provider });
        assert.equal(st.status, 200);
        const go = await req("GET", new URL(st.data.url).pathname + new URL(st.data.url).search);
        assert.equal(go.status, 302);
        const state = new URL(go.headers.get("location")).searchParams.get("state");
        assert.equal((await req("GET", "/api/auth/poll?id=" + st.data.id)).data.status, "pending");
        const cb = await req("GET", `/api/auth/callback/${provider}?state=${state}&code=${code}`);
        assert.match(cb.data, /로그인 완료/);
        const poll = await req("GET", "/api/auth/poll?id=" + st.data.id);
        assert.equal(poll.data.status, "done");
        assert.equal((await req("GET", "/api/auth/poll?id=" + st.data.id)).data.status, "expired");   // 토큰은 한 번만
        return poll.data;
    }
    try {
        assert.deepEqual((await req("GET", "/api/auth/providers")).data.providers.map((p) => p.id), ["google", "apple"]);
        assert.equal((await req("POST", "/api/auth/start", { provider: "naver" })).status, 400);
        const a = await login("google", "111");
        const again = await login("google", "111");
        assert.equal(again.account.id, a.account.id);                 // 같은 사람 = 같은 계정
        // Android 앱 안 로그인: 같은 Google 사람이면 브라우저 로그인과 같은 계정
        assert.equal((await req("POST", "/api/auth/native/start", { provider: "apple" })).status, 400);
        const ns = await req("POST", "/api/auth/native/start", { provider: "google" });
        assert.equal(ns.data.client_id, "web-client");
        const nf = await req("POST", "/api/auth/native/finish", { id: ns.data.id, id_token: `idtok|111|${ns.data.nonce}` });
        assert.equal(nf.status, 200);
        assert.equal(nf.data.account.id, a.account.id);
        assert.equal((await req("GET", "/api/account", undefined, { Authorization: "Bearer " + nf.data.token })).status, 200);
        assert.equal((await req("POST", "/api/auth/native/finish", { id: ns.data.id, id_token: `idtok|111|${ns.data.nonce}` })).status, 400);  // 한 번만
        const ns2 = await req("POST", "/api/auth/native/start", { provider: "google" });
        assert.equal((await req("POST", "/api/auth/native/finish", { id: ns2.data.id, id_token: "idtok|111|other-nonce" })).status, 401);    // nonce 다름
        const ns3 = await req("POST", "/api/auth/native/start", { provider: "google" });
        assert.equal((await req("POST", "/api/auth/native/finish", { id: ns3.data.id, id_token: "forged" })).status, 401);
        const k = await login("apple", "111");
        assert.notEqual(k.account.id, a.account.id);
        // 저장된 것은 해시뿐 (원래 번호가 DB 에 없음)
        assert.ok(!JSON.stringify(db.prepare("SELECT * FROM accounts").all()).includes("sub-111"));
        const auth = { Authorization: "Bearer " + a.token };
        let me = await req("GET", "/api/account", undefined, auth);
        assert.equal(me.data.account.plays.phase, "beta");
        assert.equal(me.data.account.plays.unlimited, true);
        assert.equal(me.data.account.plays.tokens, 3);      // 가입 선물 3개 (가입한 날은 매일 보너스 없음)

        // 게임 서버: 로그인 확인, 베타에는 토큰 차감 없음
        assert.equal((await req("POST", "/internal/account/verify", { token: a.token })).data.account.id, a.account.id);
        assert.equal((await req("POST", "/internal/account/verify", { token: "x" })).data.account, null);
        assert.equal((await req("POST", "/internal/plays/start", { accounts: [a.account.id] })).data.ok, true);

        // 정식 출시로 전환 → 가입 첫날 보너스 3개
        const adm = await req("POST", "/admin/api/login", { credential: "ok:owner@gmail.com" }, { "X-SPW-Admin": "1" });
        const cookie = adm.headers.get("set-cookie").split(";")[0];
        const ah = { "X-SPW-Admin": "1", cookie };
        assert.equal((await req("GET", "/admin/api/policy", undefined, ah)).data.policy.daily_free, 1);   // 기본: 매일 보너스 1개
        assert.equal((await req("PUT", "/admin/api/policy", { phase: "live", daily_free: 3, ad_reward: 1, ad_daily_max: 2 }, ah)).status, 200);
        db.prepare("UPDATE accounts SET tokens = 0, token_day = ''").run();     // 정식 첫날처럼 (베타 때 받은 보너스 1개는 지움)
        for (let i = 0; i < 3; i++) assert.equal((await req("POST", "/internal/plays/start", { accounts: [a.account.id, k.account.id] })).data.ok, true);
        let blocked = await req("POST", "/internal/plays/start", { accounts: [a.account.id, k.account.id] });
        assert.equal(blocked.data.ok, false);
        assert.deepEqual(blocked.data.blocked.sort(), [a.account.id, k.account.id].sort());
        me = await req("GET", "/api/account", undefined, auth);
        assert.equal(me.data.account.plays.left, 0);
        assert.equal(me.data.account.plays.tokens, 0);

        // 보상형 광고 (AdMob SSV 서명) → 토큰 +1, 같은 거래는 한 번만, 하루 최대 2번
        const ssv = (tx) => {
            const msg = `ad_network=1&ad_unit=2&custom_data=${a.account.id}&reward_amount=1&reward_item=play&timestamp=1&transaction_id=${tx}&user_id=${a.account.id}`;
            const sig = crypto.sign("sha256", Buffer.from(msg), privateKey).toString("base64url");
            return `/api/ads/ssv?${msg}&signature=${sig}&key_id=42`;
        };
        assert.equal((await req("GET", ssv("t1").replace("reward_amount=1", "reward_amount=9"))).status, 403);   // 위조
        assert.equal((await req("GET", ssv("t1"))).data.ok, true);
        assert.equal((await req("GET", ssv("t1"))).data.ok, false);
        assert.equal((await req("POST", "/internal/plays/start", { accounts: [a.account.id] })).data.ok, true);
        assert.equal((await req("GET", ssv("t2"))).data.ok, true);
        assert.equal((await req("GET", ssv("t3"))).data.ok, false);     // 하루 최대 2번
        assert.equal((await req("GET", "/api/account", undefined, auth)).data.account.plays.tokens, 1);   // 광고 토큰은 쌓인다

        // 다음 날: 토큰이 남아 있으면 보너스 없음, 0개면 보너스
        db.prepare("UPDATE accounts SET token_day = '2000-01-01'").run();
        assert.equal((await req("GET", "/api/account", undefined, auth)).data.account.plays.tokens, 1);
        const kAuth = { Authorization: "Bearer " + k.token };
        assert.equal((await req("GET", "/api/account", undefined, kAuth)).data.account.plays.tokens, 3);
        // 관리자가 토큰 직접 지정
        assert.equal((await req("PUT", "/admin/api/accounts/" + a.account.id, { ad_free: false, note: "", tokens: 5 }, ah)).status, 200);
        assert.equal((await req("GET", "/api/account", undefined, auth)).data.account.plays.tokens, 5);

        // 광고 제거(관리자 수동 지급) → 무제한
        assert.equal((await req("PUT", "/admin/api/accounts/" + k.account.id, { ad_free: true, note: "테스트" }, ah)).status, 200);
        assert.equal((await req("POST", "/internal/plays/start", { accounts: [k.account.id] })).data.ok, true);

        // 계정 삭제 → 토큰 무효
        assert.equal((await req("DELETE", "/api/account", undefined, auth)).status, 200);
        assert.equal((await req("GET", "/api/account", undefined, auth)).status, 401);
        assert.equal(db.prepare("SELECT COUNT(*) AS n FROM accounts").get().n, 1);
    } finally { srv.close(); }
});

test("접속·플레이 기록: 받기·사람별 요약·자세히·30일 정리", async () => {
    const db = openDb(":memory:");
    const app = createApp({ db, clientId: "", ownerEmails: ["owner@gmail.com"], verifyGoogle: fakeVerify, secureCookie: false });
    const srv = http.createServer(app);
    await new Promise((r) => srv.listen(0, r));
    const base = `http://127.0.0.1:${srv.address().port}`;
    let cookie = "";
    const call = async (method, path, body) => {
        const r = await fetch(base + path, { method, body: body === undefined ? undefined : JSON.stringify(body),
            headers: { "Content-Type": "application/json", "X-SPW-Admin": "1", cookie } });
        const sc = r.headers.get("set-cookie");
        if (sc) cookie = sc.split(";")[0];
        return { status: r.status, data: await r.json().catch(() => ({})) };
    };
    try {
        const t = Date.now() / 1000;
        const dev = "a".repeat(32);
        const ev = (dt, kind, extra = {}) => ({ t: t - 3600 + dt, kind, account: "ABCDEF123456", device: dev, nick: "철수", ...extra });
        const r = await call("POST", "/internal/activity", { events: [
            ev(0, "login", { detail: { ver: "0.44.0" } }),
            ev(5, "room_create", { room: "방 (#1)", game: "water_battle", detail: { gname: "워터그라운드" } }),
            ev(10, "game_start", { room: "방 (#1)", game: "water_battle", detail: { gname: "워터그라운드", round: 1, total: 3, players: 2 } }),
            ev(190, "game_end", { room: "방 (#1)", game: "water_battle", detail: { rank: 1, of: 6, secs: 180, gname: "워터그라운드" } }),
            ev(300, "logout", { detail: { secs: 300 } }),
            { t, kind: "login", device: "b".repeat(32), nick: "손님" },
            { t, kind: "hack", account: "ABCDEF123456" },                          // 모르는 종류
            { t: t - 40 * 86400, kind: "login", account: "ABCDEF123456" },          // 30일 넘은 것
            { t, kind: "login" },                                                   // 사람 없음
        ] });
        assert.equal(r.data.added, 6);
        assert.equal((await call("GET", "/admin/api/activity/users")).status, 401);
        await call("POST", "/admin/api/login", { credential: "ok:owner@gmail.com" });
        let u = await call("GET", "/admin/api/activity/users");
        assert.equal(u.data.users.length, 2);
        const cs = u.data.users.find((x) => x.account === "ABCDEF123456");
        assert.equal(cs.nick, "철수");
        assert.equal(cs.logins, 1);
        assert.equal(cs.games, 1);
        assert.equal(cs.play_secs, 180);
        assert.equal(cs.online, false);
        u = await call("GET", "/admin/api/activity/users?q=손님");
        assert.deepEqual(u.data.users.map((x) => x.nick), ["손님"]);
        const d = await call("GET", "/admin/api/activity?user=a:ABCDEF123456");
        assert.equal(d.data.events.length, 5);
        assert.equal(d.data.events[0].kind, "logout");
        assert.deepEqual(d.data.games, [{ game: "water_battle", n: 1, solo: 0, wins: 1, secs: 180 }]);
        assert.equal((await call("GET", "/admin/api/activity?user=zzz")).status, 400);
        // 게임(앱)이 직접 보내는 기록: 앱 켬·끔, 혼자 하기 (기기 ID 필수, 몸의 계정·온라인 종류는 무시)
        const cdev = "c".repeat(32);
        const pub = async (body) => {
            const r = await fetch(base + "/api/activity", { method: "POST", body: JSON.stringify(body), headers: { "Content-Type": "application/json" } });
            return { status: r.status, data: await r.json().catch(() => ({})) };
        };
        assert.equal((await pub({ events: [{ t, kind: "app_open" }] })).status, 400);
        const c = await pub({ device: cdev, events: [
            { t: t - 100, kind: "app_open", nick: "영희", detail: { ver: "0.46.0", platform: "android" } },
            { t: t - 90, kind: "solo_start", nick: "영희", game: "gym_lift", detail: { gname: "헬창 3대 측정하기" } },
            { t: t - 30, kind: "solo_end", nick: "영희", game: "gym_lift", detail: { gname: "헬창 3대 측정하기", rank: 1, of: 4, secs: 60 } },
            { t: t - 20, kind: "solo_start", nick: "영희", game: "bomber", detail: { gname: "크레이지 봄버" } },
            { t: t - 10, kind: "solo_quit", nick: "영희", game: "bomber", detail: { gname: "크레이지 봄버", secs: 10 } },
            { t: t - 5, kind: "app_close", nick: "영희", detail: { secs: 95 } },
            { t, kind: "game_end", nick: "영희", account: "ABCDEF123456", detail: { rank: 1, secs: 999 } },   // 온라인 기록은 게임 서버만
            "이상한 값",
        ] });
        assert.equal(c.status, 200);
        assert.equal(c.data.added, 6);
        u = await call("GET", "/admin/api/activity/users?q=영희");
        assert.equal(u.data.users.length, 1);
        const yh = u.data.users[0];
        assert.equal(yh.account, "");
        assert.equal(yh.device, cdev);
        assert.equal(yh.app_opens, 1);
        assert.equal(yh.app_secs, 95);
        assert.equal(yh.solo_games, 2);
        assert.equal(yh.solo_finished, 1);
        assert.equal(yh.games, 0);
        assert.equal(yh.play_secs, 70);
        const yd = await call("GET", "/admin/api/activity?user=d:" + cdev);
        assert.deepEqual(yd.data.games.map((g) => [g.game, g.n, g.solo, g.wins, g.secs]).sort(), [["bomber", 0, 1, 0, 10], ["gym_lift", 0, 1, 1, 60]]);
        // 기기마다 1분에 20번까지
        let last = 0;
        for (let i = 0; i < 25; i++) last = (await pub({ device: "d".repeat(32), events: [] })).status;
        assert.equal(last, 429);
        // 30일 지나면 지움
        app.purgeOld(Date.now() + 31 * 864e5);
        u = await call("GET", "/admin/api/activity/users");
        assert.equal(u.data.users.length, 0);
    } finally { srv.close(); }
});

test("결제: Google Play 구매 확인·토스 웹 결제 → 구매함", async () => {
    const crypto = await import("node:crypto");
    const { privateKey } = crypto.generateKeyPairSync("rsa", { modulusLength: 2048 });
    const sa = { client_email: "play@x.iam.gserviceaccount.com", private_key: privateKey.export({ type: "pkcs8", format: "pem" }) };
    const providers = { google: { authorizeUrl: (s) => "https://fake-google/auth?state=" + s.id, exchange: async (q) => "sub-" + q.code } };
    const calls = [];
    const purchases = { "tok-good": { purchaseState: 0, acknowledgementState: 0, orderId: "GPA.1" }, "tok-pending": { purchaseState: 2 } };
    const fetchImpl = async (u, o = {}) => {
        const url = String(u);
        calls.push([o.method || "GET", url]);
        const res = (status, data) => ({ ok: status < 300, status, json: async () => data, text: async () => JSON.stringify(data) });
        if (url === "https://oauth2.googleapis.com/token") return res(200, { access_token: "at" });
        const m = url.match(/\/tokens\/([^/:]+)(:acknowledge)?$/);
        if (m) return m[2] ? res(200, {}) : (purchases[decodeURIComponent(m[1])] ? res(200, purchases[decodeURIComponent(m[1])]) : res(400, { error: { message: "bad" } }));
        if (url === "https://api.tosspayments.com/v1/payments/confirm") {
            const b = JSON.parse(o.body);
            assert.match(o.headers.Authorization, /^Basic /);
            return b.paymentKey === "pk-ok" ? res(200, { status: "DONE" }) : res(400, { code: "REJECT", message: "거절됨" });
        }
        return res(404, {});
    };
    const db = openDb(":memory:");
    const env = { TOSS_CLIENT_KEY: "test_ck", TOSS_SECRET_KEY: "test_sk", PLAY_SERVICE_ACCOUNT_JSON: JSON.stringify(sa) };
    const srv = http.createServer(createApp({ db, clientId: "", ownerEmails: [], verifyGoogle: fakeVerify, secureCookie: false, providers, fetchImpl, env }));
    await new Promise((r) => srv.listen(0, r));
    const base = `http://127.0.0.1:${srv.address().port}`;
    const req = async (method, path, body, headers = {}) => {
        const r = await fetch(base + path, { method, redirect: "manual", body: body === undefined ? undefined : JSON.stringify(body), headers: { "Content-Type": "application/json", ...headers } });
        return { status: r.status, data: await r.text().then((t) => { try { return JSON.parse(t); } catch { return t; } }) };
    };
    async function login(code) {
        const st = await req("POST", "/api/auth/start", { provider: "google" });
        const go = await fetch(st.data.url.replace(/^https:\/\/[^/]+/, base), { redirect: "manual" });
        const state = new URL(go.headers.get("location")).searchParams.get("state");
        await req("GET", `/api/auth/callback/google?state=${state}&code=${code}`);
        return (await req("GET", "/api/auth/poll?id=" + st.data.id)).data;
    }
    const adFree = async (tok) => (await req("GET", "/api/account", undefined, { Authorization: "Bearer " + tok })).data.account.ad_free;
    try {
        const info = (await req("GET", "/api/purchase/info")).data;
        assert.equal(info.price_krw, 3300);
        assert.equal(info.web, true);
        assert.equal(info.google, true);

        // Google Play
        const a = await login("p1"), b = await login("p2");
        const H = (t) => ({ Authorization: "Bearer " + t.token });
        assert.equal((await req("POST", "/api/purchase/google", { product_id: "remove_ads", purchase_token: "tok-good" })).status, 401);
        assert.equal((await req("POST", "/api/purchase/google", { product_id: "coins", purchase_token: "tok-good" }, H(a))).status, 400);
        assert.equal((await req("POST", "/api/purchase/google", { product_id: "remove_ads", purchase_token: "tok-pending" }, H(a))).status, 400);
        assert.equal((await req("POST", "/api/purchase/google", { product_id: "remove_ads", purchase_token: "tok-fake" }, H(a))).status, 400);
        assert.equal(await adFree(a.token), false);
        assert.equal((await req("POST", "/api/purchase/google", { product_id: "remove_ads", purchase_token: "tok-good" }, H(a))).status, 200);
        assert.equal(await adFree(a.token), true);
        assert.ok(calls.some(([m, u]) => m === "POST" && u.endsWith(":acknowledge")));
        // 같은 구매를 다시 보내면 괜찮고(복원), 다른 계정은 못 씀
        assert.equal((await req("POST", "/api/purchase/google", { product_id: "remove_ads", purchase_token: "tok-good" }, H(a))).status, 200);
        assert.equal((await req("POST", "/api/purchase/google", { product_id: "remove_ads", purchase_token: "tok-good" }, H(b))).status, 400);
        assert.equal(await adFree(b.token), false);

        // 토스 웹 결제
        assert.equal((await req("POST", "/api/purchase/web/start", {}, H(a))).status, 409);       // 이미 구매함
        const st = await req("POST", "/api/purchase/web/start", {}, H(b));
        assert.equal(st.status, 200);
        const order = new URL(st.data.url).searchParams.get("o");
        const page = await req("GET", "/api/purchase/checkout?o=" + order);
        assert.match(page.data, /3,300원/);
        assert.match(page.data, /js\.tosspayments\.com/);
        assert.match((await req("GET", `/api/purchase/toss/success?orderId=${order}&paymentKey=pk-ok&amount=100`)).data, /결제 실패/);   // 금액 바꿔치기
        assert.match((await req("GET", `/api/purchase/toss/success?orderId=${order}&paymentKey=pk-bad&amount=3300`)).data, /거절됨/);
        assert.equal(await adFree(b.token), false);
        const st2 = await req("POST", "/api/purchase/web/start", {}, H(b));
        const order2 = new URL(st2.data.url).searchParams.get("o");
        assert.match((await req("GET", `/api/purchase/toss/success?orderId=${order2}&paymentKey=pk-ok&amount=3300`)).data, /결제 완료/);
        assert.equal(await adFree(b.token), true);
        assert.match((await req("GET", `/api/purchase/toss/success?orderId=${order2}&paymentKey=pk-ok&amount=3300`)).data, /결제 완료/);  // 새로 고침해도 괜찮음
        assert.match((await req("GET", "/api/purchase/toss/fail?message=취소")).data, /결제하지 않았어요/);
        assert.equal(db.prepare("SELECT COUNT(*) AS n FROM purchases WHERE status = 'done'").get().n, 2);
        // 환불 판단: 구매함이 된 뒤 시작한 판수 (베타에도 셈)
        const pidB = (await req("GET", "/api/account", undefined, H(b))).data.account.id;
        assert.equal(db.prepare("SELECT paid_plays FROM accounts WHERE public_id = ?").get(pidB).paid_plays, 0);
        await req("POST", "/internal/plays/start", { accounts: [pidB] });
        assert.equal(db.prepare("SELECT paid_plays FROM accounts WHERE public_id = ?").get(pidB).paid_plays, 1);
    } finally { srv.close(); }
});
