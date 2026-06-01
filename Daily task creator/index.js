require('dotenv').config();
const { Client } = require("@notionhq/client");
const cron = require("node-cron");

// ─── CONFIG ───────────────────────────────────────────────────────────────────
const NOTION_TOKEN = process.env.NOTION_TOKEN;
const DATABASE_ID = "0ff6ea30c28c4e0485c02eebb204ac59";

const TASKS = [
  "Build a prototype of Phantom Operator",
  "Learn about UPI entire infrastructure",
  "CPT course learning",
  "Maths in AI - Detailed",
  "Market and user research",
  "Design thinking and creativity",
  "Python course",
  "Tensorflow for deep learning",
  "Building UPI centric solutions",
  "Data science course",
  "Building a GPT (understand all concepts involved)",
  "SQL course",
  "Langchain course",
];
// ──────────────────────────────────────────────────────────────────────────────

const notion = new Client({ auth: NOTION_TOKEN });

function getTodayIST() {
  // Returns today's date in IST as YYYY-MM-DD
  const now = new Date();
  const istOffset = 5.5 * 60 * 60 * 1000;
  const ist = new Date(now.getTime() + istOffset);
  return ist.toISOString().split("T")[0];
}

async function createDailyEntries() {
  const date = getTodayIST();
  console.log(`\n[${new Date().toISOString()}] Creating entries for ${date}...`);

  const results = await Promise.allSettled(
    TASKS.map((task) =>
      notion.pages.create({
        parent: { database_id: DATABASE_ID },
        properties: {
          "Entry Title": {
            title: [{ text: { content: task } }],
          },
          "Task Name": {
            rich_text: [{ text: { content: task } }],
          },
          Date: {
            date: { start: date },
          },
          Status: {
            select: { name: "In Progress" },
          },
        },
      })
    )
  );

  const succeeded = results.filter((r) => r.status === "fulfilled").length;
  const failed = results.filter((r) => r.status === "rejected").length;

  console.log(`✅ Created: ${succeeded} entries`);
  if (failed > 0) {
    console.log(`❌ Failed: ${failed} entries`);
    results
      .filter((r) => r.status === "rejected")
      .forEach((r, i) => console.log(`   Task ${i + 1}: ${r.reason?.message}`));
  }
}

// ─── CRON: runs every day at 5:00 AM IST ─────────────────────────────────────
// IST is UTC+5:30, so 5:00 AM IST = 23:30 UTC (previous day)
cron.schedule("30 23 * * *", () => {
  createDailyEntries();
}, {
  timezone: "UTC",
});

console.log("🕐 Scheduler started. Entries will be created daily at 5:00 AM IST.");
console.log("   Running once now for today as a test...\n");

// Run immediately on start as a test
createDailyEntries();
