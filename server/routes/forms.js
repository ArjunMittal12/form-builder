const express = require('express');
const pool    = require('../db');
const { requireAuth } = require('./auth');

const router = express.Router();

// GET /api/forms  — list all forms (with eligibility check tagged)
router.get('/', requireAuth, async (req, res, next) => {
    try {
        const [forms] = await pool.query(
            `SELECT f.*, u.username AS creator_name
               FROM forms f JOIN users u ON u.user_id = f.creator_id
              ORDER BY f.created_at DESC`);
        res.json(forms);
    } catch (e) { next(e); }
});

// GET /api/forms/mine — forms created by current user
router.get('/mine', requireAuth, async (req, res, next) => {
    try {
        const [rows] = await pool.query(
            'SELECT * FROM forms WHERE creator_id = ? ORDER BY created_at DESC',
            [req.user.user_id]);
        res.json(rows);
    } catch (e) { next(e); }
});

// GET /api/forms/:id — full definition (questions, options, predicates)
router.get('/:id', requireAuth, async (req, res, next) => {
    try {
        const id = req.params.id;
        const [forms]    = await pool.query('SELECT * FROM forms WHERE form_id = ?', [id]);
        if (!forms.length) return res.status(404).json({ error: 'Form not found' });
        const [questions] = await pool.query('SELECT * FROM questions WHERE form_id = ? ORDER BY q_order', [id]);
        const qIds = questions.map(q => q.question_id);
        let options = [];
        if (qIds.length) {
            [options] = await pool.query(
                'SELECT * FROM question_options WHERE question_id IN (?) ORDER BY opt_order', [qIds]);
        }
        const [predicates] = await pool.query('SELECT * FROM eligibility_predicates WHERE form_id = ?', [id]);

        // REQ 2: eligibility check via stored procedure
        await pool.query('CALL sp_check_eligibility(?, ?, @ok)', [req.user.user_id, id]);
        const [[{ ok }]] = await pool.query('SELECT @ok AS ok');

        // already submitted?
        const [respRows] = await pool.query(
            'SELECT response_id FROM responses WHERE form_id = ? AND user_id = ?',
            [id, req.user.user_id]);

        res.json({
            form: forms[0],
            questions: questions.map(q => ({
                ...q,
                options: options.filter(o => o.question_id === q.question_id)
            })),
            predicates,
            eligible: ok === 1,
            already_submitted: respRows.length > 0
        });
    } catch (e) { next(e); }
});

// POST /api/forms — create form with questions, options, predicates
router.post('/', requireAuth, async (req, res, next) => {
    const conn = await pool.getConnection();
    try {
        await conn.beginTransaction();
        const {
            title, description, start_dt, end_dt,
            show_stats_realtime, is_mandatory,
            questions, predicates, mandatory_user_ids
        } = req.body;

        const [r] = await conn.query(
            `INSERT INTO forms
             (creator_id, title, description, start_dt, end_dt, show_stats_realtime, is_mandatory)
             VALUES (?, ?, ?, ?, ?, ?, ?)`,
            [req.user.user_id, title, description, start_dt, end_dt,
             show_stats_realtime ? 1 : 0, is_mandatory ? 1 : 0]);
        const formId = r.insertId;

        // questions + options
        for (let i = 0; i < (questions || []).length; i++) {
            const q = questions[i];
            const [qr] = await conn.query(
                `INSERT INTO questions
                 (form_id, q_order, q_text, q_type, is_required, default_value,
                  min_val, max_val, min_len, max_len)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
                [formId, i + 1, q.q_text, q.q_type, q.is_required ? 1 : 0,
                 q.default_value || null,
                 q.min_val ?? null, q.max_val ?? null,
                 q.min_len ?? null, q.max_len ?? null]);
            const qid = qr.insertId;
            if (q.q_type === 'mcq' && Array.isArray(q.options)) {
                for (let j = 0; j < q.options.length; j++) {
                    await conn.query(
                        'INSERT INTO question_options (question_id, opt_order, opt_text) VALUES (?, ?, ?)',
                        [qid, j + 1, q.options[j]]);
                }
            }
        }

        // eligibility predicates
        for (const p of (predicates || [])) {
            await conn.query(
                'INSERT INTO eligibility_predicates (form_id, attribute, operator, value) VALUES (?, ?, ?, ?)',
                [formId, p.attribute, p.operator, p.value]);
        }

        // mandatory recipients
        if (is_mandatory && Array.isArray(mandatory_user_ids)) {
            for (const uid of mandatory_user_ids) {
                await conn.query(
                    'INSERT INTO mandatory_recipients (form_id, user_id) VALUES (?, ?)',
                    [formId, uid]);
            }
        }

        await conn.commit();
        res.json({ form_id: formId });
    } catch (e) {
        await conn.rollback();
        next(e);
    } finally {
        conn.release();
    }
});

// GET /api/forms/:id/stats — REQ 5: aggregated statistics from views
router.get('/:id/stats', requireAuth, async (req, res, next) => {
    try {
        const id = req.params.id;
        const [forms] = await pool.query('SELECT * FROM forms WHERE form_id = ?', [id]);
        if (!forms.length) return res.status(404).json({ error: 'Form not found' });
        const form = forms[0];

        // privacy: if not real-time and form not yet locked/expired, only creator can view
        const expired = new Date(form.end_dt) < new Date() || form.is_locked === 1;
        if (!form.show_stats_realtime && !expired && form.creator_id !== req.user.user_id) {
            return res.status(403).json({ error: 'Stats are hidden until the form closes.' });
        }

        const [numeric] = await pool.query('SELECT * FROM v_stats_numeric WHERE form_id = ?', [id]);
        const [mcq]     = await pool.query('SELECT * FROM v_stats_mcq     WHERE form_id = ?', [id]);
        const [yesno]   = await pool.query('SELECT * FROM v_stats_yesno   WHERE form_id = ?', [id]);
        const [total]   = await pool.query('SELECT COUNT(*) AS total FROM responses WHERE form_id = ?', [id]);

        res.json({ form, total: total[0].total, numeric, mcq, yesno });
    } catch (e) { next(e); }
});

// GET /api/forms/:id/non-responders — REQ 6
router.get('/:id/non-responders', requireAuth, async (req, res, next) => {
    try {
        const id = req.params.id;
        const [forms] = await pool.query('SELECT * FROM forms WHERE form_id = ?', [id]);
        if (!forms.length) return res.status(404).json({ error: 'Form not found' });
        if (forms[0].creator_id !== req.user.user_id) {
            return res.status(403).json({ error: 'Only the creator can view this.' });
        }
        const [rows] = await pool.query(
            'SELECT * FROM v_non_responders WHERE form_id = ?', [id]);
        res.json(rows);
    } catch (e) { next(e); }
});

module.exports = router;
