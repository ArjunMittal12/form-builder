const express = require('express');
const bodyParser = require('body-parser');
const cors = require('cors');
const { v4: uuidv4 } = require('uuid');

const app = express();
app.use(cors());
app.use(bodyParser.json());

const fs = require('fs');
const DATA_FILE = './data.json';

function loadData() {
    try {
        const raw = fs.readFileSync(DATA_FILE, 'utf8');
        return JSON.parse(raw);
    } catch (e) {
        return { users: [], forms: [], questions: [], responses: [] };
    }
}

function saveData(data) {
    fs.writeFileSync(DATA_FILE, JSON.stringify(data, null, 2));
}

// load persistent data
const data = loadData();
let users = data.users || [];
let forms = data.forms || [];
let questions = data.questions || [];
let responses = data.responses || [];

// tokens are ephemeral
const tokens = {};

function auth(req, res, next) {
    const h = req.headers.authorization || '';
    const t = h.replace('Bearer ', '');
    const uid = tokens[t];
    if (!uid) return res.status(401).json({ error: 'Unauthorized' });
    req.user = users.find(u => u.id === uid);
    next();
}

app.post('/api/auth/register', (req, res) => {
    const { username, password } = req.body;
    if (!username || !password) return res.status(400).json({ error: 'Missing' });
    if (users.find(u => u.username === username)) return res.status(400).json({ error: 'User exists' });
    const id = users.length ? Math.max(...users.map(u => u.id)) + 1 : 1;
    users.push({ id, username, password, role: 'respondent' });
    saveData({ users, forms, questions, responses });
    res.json({ success: true });
});

app.post('/api/auth/login', (req, res) => {
    const { username, password } = req.body;
    const u = users.find(x => x.username === username && x.password === password);
    if (!u) return res.status(401).json({ error: 'Bad credentials' });
    const token = uuidv4();
    tokens[token] = u.id;
    res.json({ token });
});

app.get('/api/forms/:id', auth, (req, res) => {
    const id = +req.params.id;
    const form = forms.find(f => f.form_id === id);
    if (!form) return res.status(404).json({ error: 'Not found' });
    const qs = questions.filter(q => q.form_id === id);
    res.json({ form, questions: qs, predicates: [], eligible: true, already_submitted: false });
});

app.get('/api/forms', auth, (req, res) => {
    // return list of forms with some metadata
    const list = forms.map(f => ({
        form_id: f.form_id,
        title: f.title,
        description: f.description,
        end_dt: f.end_dt,
        is_locked: !!f.is_locked,
        is_mandatory: !!f.is_mandatory,
        creator_name: f.creator_name || 'Admin'
    }));
    res.json(list);
});

app.post('/api/responses', auth, (req, res) => {
    const { form_id, answers } = req.body;
    if (!form_id || !answers) return res.status(400).json({ error: 'Invalid' });
    const id = responses.length ? Math.max(...responses.map(r => r.id)) + 1 : 1;
    responses.push({ id, user_id: req.user.id, form_id, answers, ts: new Date().toISOString() });
    saveData({ users, forms, questions, responses });
    res.json({ success: true });
});

app.use(express.static('.'));

const PORT = process.env.PORT || 3000;
app.listen(PORT, () => console.log('Server listening on', PORT));
