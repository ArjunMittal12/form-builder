const express = require('express');
const pool    = require('../db');
const { requireAuth } = require('./auth');

const router = express.Router();

// POST /api/responses — submit a filled form
// body: { form_id, answers: [ { question_id, ans_text?, ans_numeric?, ans_option_id? } ] }
router.post('/', requireAuth, async (req, res, next) => {
    const conn = await pool.getConnection();
    try {
        const { form_id, answers } = req.body;
        if (!form_id || !Array.isArray(answers)) {
            return res.status(400).json({ error: 'form_id and answers required' });
        }

        // REQ 2: eligibility
        await conn.query('CALL sp_check_eligibility(?, ?, @ok)', [req.user.user_id, form_id]);
        const [[{ ok }]] = await conn.query('SELECT @ok AS ok');
        if (ok !== 1) return res.status(403).json({ error: 'You are not eligible for this form.' });

        await conn.beginTransaction();

        // REQ 3: trigger trg_response_before_insert rejects if locked/expired
        const [r] = await conn.query(
            'INSERT INTO responses (form_id, user_id) VALUES (?, ?)',
            [form_id, req.user.user_id]);
        const responseId = r.insertId;

        // REQ 4: trigger trg_answer_before_insert validates each answer
        for (const a of answers) {
            await conn.query(
                `INSERT INTO answers (response_id, question_id, ans_text, ans_numeric, ans_option_id)
                 VALUES (?, ?, ?, ?, ?)`,
                [responseId, a.question_id,
                 a.ans_text ?? null,
                 a.ans_numeric ?? null,
                 a.ans_option_id ?? null]);
        }

        await conn.commit();
        res.json({ response_id: responseId });
    } catch (e) {
        await conn.rollback();
        next(e);
    } finally {
        conn.release();
    }
});

module.exports = router;
