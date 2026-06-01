# Notion Daily Task Creator

Auto-creates your 13 task entries in Notion every day at 5:00 AM IST.

---

## Setup

### 1. Install dependencies
```bash
npm install
```

### 2. Get your Notion API token
1. Go to https://www.notion.so/my-integrations
2. Click "New integration"
3. Name it "Daily Task Creator", select your workspace
4. Copy the "Internal Integration Token"

### 3. Share your database with the integration
1. Open your Daily Task Log database in Notion
2. Click the "..." menu (top right) → "Connections"
3. Search for "Daily Task Creator" and connect it

### 4. Set your token as an environment variable
```bash
export NOTION_TOKEN=secret_xxxxxxxxxxxxxxxx
```

Or create a `.env` file (install dotenv if needed):
```
NOTION_TOKEN=secret_xxxxxxxxxxxxxxxx
```

### 5. Run it
```bash
npm start
```

It will:
- Create today's entries immediately (as a test)
- Then run every day at 5:00 AM IST automatically

---

## Deploy to Railway (free, always-on)

1. Push this folder to a GitHub repo
2. Go to https://railway.app → New Project → Deploy from GitHub
3. Add environment variable: `NOTION_TOKEN=your_token`
4. Deploy — done. It runs 24/7 for free.

---

## Tasks included
1. Build a prototype of Phantom Operator
2. Learn about UPI entire infrastructure
3. CPT course learning
4. Maths in AI - Detailed
5. Market and user research
6. Design thinking and creativity
7. Python course
8. Tensorflow for deep learning
9. Building UPI centric solutions
10. Data science course
11. Building a GPT (understand all concepts involved)
12. SQL course
13. Langchain course
