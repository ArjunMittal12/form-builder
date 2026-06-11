const API = (() => {
    const _tokenKey = 'token';
    function token() { return localStorage.getItem(_tokenKey) || '' }

    // choose sensible base URL: currently use current origin when served from http(s),
    // otherwise fallback to localhost:3001 for local demo server
    const baseUrl = (location && location.origin && location.protocol.startsWith('http'))
        ? location.origin
        : 'http://localhost:3001';

    async function call(method, url, body) {
        const headers = { 'Content-Type': 'application/json' };
        if (token()) headers['Authorization'] = 'Bearer ' + token();
        const opts = { method, headers };
        if (body !== undefined) opts.body = JSON.stringify(body);
        const res = await fetch((url.startsWith('http') ? url : baseUrl + url), opts);
        const data = await res.json().catch(() => ({}));
        if (!res.ok) throw new Error(data.error || ('HTTP ' + res.status));
        return data;
    }

    return {
        baseUrl,
        get:  (u)    => call('GET', u),
        post: (u, b) => call('POST', u, b),
        setToken: (t) => localStorage.setItem(_tokenKey, t),
        clearToken: () => localStorage.removeItem(_tokenKey),
        loggedIn: () => !!token()
    };
})();

function showError(msg) {
    const e = document.getElementById('error');
    if (e) { e.textContent = msg; e.style.display = 'block'; }
}
function showSuccess(msg) {
    const e = document.getElementById('success');
    if (e) { e.textContent = msg; e.style.display = 'block'; }
}
function logout() {
    API.clearToken();
    location.href = 'index.html';
}
function requireLogin() {
    if (!API.loggedIn()) location.href = 'index.html';
}
