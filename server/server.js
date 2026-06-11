const express = require('express');
const cors = require('cors');
const path = require('path');

const authRoutes      = require('./routes/auth');
const formsRoutes     = require('./routes/forms');
const responsesRoutes = require('./routes/responses');

const app = express();
const PORT = process.env.PORT || 3000;

app.use(cors());
app.use(express.json());
app.use(express.static(path.join(__dirname, '..', 'public')));

app.use('/api/auth',      authRoutes);
app.use('/api/forms',     formsRoutes);
app.use('/api/responses', responsesRoutes);

app.use((err, req, res, next) => {
    console.error(err);
    res.status(err.status || 500).json({ error: err.sqlMessage || err.message || 'Server error' });
});

app.listen(PORT, () => {
    console.log(`Form Builder running at http://localhost:${PORT}`);
});
