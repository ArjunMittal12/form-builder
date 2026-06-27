# Form Builder — DBS Lab Mini Project

A web-based dynamic form builder (Google-Forms-style) built for **CSE 2212 — DBS Lab**.
Stack: **MySQL · Node.js (Express) · plain HTML/CSS/JS**.

The project deliberately pushes as much logic as possible into the database
(triggers, stored procedures, events, views, check constraints) so it
demonstrates real DBMS features rather than just CRUD.

---

## 1. Project structure

```
form-builder/
├── db/
│   ├── schema.sql      # tables, constraints, triggers, events, procedures, views
│   └── seed.sql        # demo users, sample form, eligibility, mandatory list
├── server/
│   ├── server.js       # Express bootstrap
│   ├── db.js           # mysql2 connection pool
│   └── routes/
│       ├── auth.js
│       ├── forms.js
│       └── responses.js
├── public/             # frontend (vanilla HTML/CSS/JS)
│   ├── index.html      # login + register
│   ├── dashboard.html  # list of forms
│   ├── builder.html    # create form (questions + eligibility)
│   ├── fill.html       # respondent fills the form
│   ├── stats.html      # aggregations + non-responders
│   ├── css/style.css
│   └── js/api.js
├── package.json
├── .env.example
└── README.md
```

---

## 2. Setup

### Prerequisites
- **MySQL 8.x** (event scheduler enabled)
- **Node.js 18+**

### Steps

```bash
# 1. Load the schema and seed data
mysql -u root -p < db/schema.sql
mysql -u root -p < db/seed.sql

# 2. Install backend dependencies
npm install

# 3. Configure DB credentials
cp .env.example .env
# edit .env with your MySQL password

# 4. Start the server
npm start
```

Then open **http://localhost:3000** in your browser.

### Demo accounts (password = `pass123` for all)
| Username | Role        | Department | Year |
|----------|-------------|------------|------|
| alice    | creator     | CSE        | 3    |
| bob      | respondent  | CSE        | 3    |
| charlie  | respondent  | CSE        | 2    |
| diana    | respondent  | ECE        | 3    |
| eve      | respondent  | CSE        | 3    |

---

## 3. Mapping to the synopsis requirements

| REQ | What the synopsis says | How it's implemented |
|-----|-----------------------|----------------------|
| **REQ 1** | Persist Users / Forms / Question Definitions / Responses with variable data types | EAV pattern: `questions` defines per-question type and constraints; `answers` holds `ans_text` / `ans_numeric` / `ans_option_id` so one table stores all response shapes |
| **REQ 2** | Eligibility Predicates checked against user attributes | `eligibility_predicates` table + stored procedure **`sp_check_eligibility`** that AND-s every predicate dynamically. Called from `/api/forms/:id` and `/api/responses` |
| **REQ 3** | Deadline enforcement via triggers / scheduled events | Trigger **`trg_response_before_insert`** rejects submissions after `end_dt` or when `is_locked=1`; event **`ev_lock_expired_forms`** runs every minute and locks expired forms |
| **REQ 4** | Validation constraints mapped to DB checks | `CHECK` constraints on `users`, `forms`, `questions`; trigger **`trg_answer_before_insert`** validates each answer against per-question min/max/length rules |
| **REQ 5** | Statistical summaries via aggregation queries | Views **`v_stats_numeric`**, **`v_stats_mcq`**, **`v_stats_yesno`** (`AVG`, `MIN`, `MAX`, `COUNT`, `GROUP BY`). Privacy flag `show_stats_realtime` enforced in the API |
| **REQ 6** | Non-responders via `NOT EXISTS` / `LEFT JOIN` | View **`v_non_responders`** uses `NOT EXISTS` against `responses`, joined with `mandatory_recipients` |

---

## 4. Suggested demo script (for the lab evaluation)

1. **Login as `alice`** (creator) and open the dashboard — show the seeded
   *CSE 3rd Year Feedback Survey*.
2. **Open Stats** — empty so far. Open Non-responders — shows `bob` and `eve`.
3. **Logout, login as `charlie`** (CSE year 2). Open the form →
   *"You are not eligible"* — proves **REQ 2** via `sp_check_eligibility`.
4. **Logout, login as `bob`** (CSE year 3). Submit the form successfully.
   Then try entering rating `15` — rejected by **REQ 4** trigger.
5. **Login as `alice`** → Stats — see live counts/averages from the views (**REQ 5**).
   Non-responders now shows only `eve` (**REQ 6**).
6. **Demo REQ 3:** in MySQL run
   `UPDATE forms SET end_dt = NOW() - INTERVAL 1 MINUTE WHERE form_id = 1;`
   then try to submit as `eve` — trigger rejects with *"Form is locked or past its deadline."*
   Within a minute the event scheduler also flips `is_locked` to `1`.
7. **Create a brand new form** from `builder.html` to show the full creation
   flow with eligibility predicates and varied question types.

---

## 5. Notes for the report

- **Schema diagram:** generate from MySQL Workbench → *Database → Reverse Engineer*.
- **Normalization:** the schema is in **3NF** — all non-key attributes depend on
  the whole key, no transitive dependencies. The EAV split (`questions`/`answers`)
  is intentional to support REQ 1's heterogeneous question types.
- **Concurrency:** form submission is wrapped in a transaction
  (`BEGIN` / `INSERT response` / `INSERT answers` / `COMMIT`) so a partial
  submission cannot occur.
- **Security caveat:** authentication uses simple SHA-256 + in-memory bearer
  tokens. This is acceptable for a lab demo; a production app would use
  bcrypt + signed JWTs and HTTPS.

---

## 6. Troubleshooting

| Symptom | Fix |
|---------|-----|
| `ER_NOT_SUPPORTED_AUTH_MODE` | Run `ALTER USER 'root'@'localhost' IDENTIFIED WITH mysql_native_password BY '...';` |
| Event doesn't run | `SET GLOBAL event_scheduler = ON;` (also set in schema.sql) |
| Trigger error on submit | That's the point — it means REQ 3/4 enforcement is working |
| `Access denied` on connect | Check `.env` credentials and that the `form_builder` database exists |
Arjun Mittal
