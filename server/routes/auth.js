const express = require('express');
const crypto  = require('crypto');
const pool    = require('../db');

const router = express.Router();

// Simple in-memory token store (lab demo only — not for production)
const tokens = new Map(); // token -> user_id

function sha256(s) { return crypto.createHash('sha256').update(s).digest('hex'); }

// Middleware: attach req.user from Bearer token
async function requireAuth(req, res, next) {
    const auth = req.headers.authorization || '';
    const token = auth.replace(/^Bearer\s+/, '');
    const userId = tokens.get(token);
    if (!userId) return res.status(401).json({ error: 'Not logged in' });
    const [rows] = await pool.query('SELECT * FROM users WHERE user_id = ?', [userId]);
    if (!rows.length) return res.status(401).json({ error: 'Invalid user' });
    req.user = rows[0];
    next();
}

// POST /api/auth/register
router.post('/register', async (req, res, next) => {
    try {
        const { username, password, email, department, year, age, role } = req.body;
        if (!username || !password || !email || !department || !year || !age) {
            return res.status(400).json({ error: 'Missing fields' });
        }
        const [r] = await pool.query(
            `INSERT INTO users (username, password_sha, email, department, year, age, role)
             VALUES (?, ?, ?, ?, ?, ?, ?)`,
            [username, sha256(password), email, department, year, age, role || 'respondent']
        );
        res.json({ user_id: r.insertId });
    } catch (e) { next(e); }
});

// POST /api/auth/login
router.post('/login', async (req, res, next) => {
    try {
        const { username, password } = req.body;
        const [rows] = await pool.query(
            'SELECT user_id, role FROM users WHERE username = ? AND password_sha = ?',
            [username, sha256(password)]
        );
        if (!rows.length) return res.status(401).json({ error: 'Invalid credentials' });
        const token = crypto.randomBytes(24).toString('hex');
        tokens.set(token, rows[0].user_id);
        res.json({ token, user_id: rows[0].user_id, role: rows[0].role });
    } catch (e) { next(e); }
});

// GET /api/auth/me
router.get('/me', requireAuth, (req, res) => {
    const { password_sha, ...safe } = req.user;
    res.json(safe);
});

module.exports = router;
module.exports.requireAuth = requireAuth;
