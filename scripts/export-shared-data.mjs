/**
 * Exports Gampetoo's canonical static TypeScript datasets (`src/data/...`) into
 * platform-neutral JSON files under `shared/data/` so iOS (SwiftUI), Android
 * (Kotlin), and future backend Edge Functions all read from the exact same
 * single source of truth.
 *
 * Usage:
 *   node scripts/export-shared-data.mjs
 */

import { mkdirSync, writeFileSync } from "node:fs";
import { resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { createServer } from "vite";

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(__dirname, "..");
const OUT_DIRS = [
  resolve(ROOT, "shared", "data"),
  resolve(ROOT, "native-ios", "GampetooCore", "Sources", "GampetooCore", "Resources"),
];

for (const dir of OUT_DIRS) {
  mkdirSync(dir, { recursive: true });
}

function writeJson(filename, data) {
  const json = JSON.stringify(data, null, 2) + "\n";
  for (const dir of OUT_DIRS) {
    writeFileSync(resolve(dir, filename), json, "utf-8");
  }
  return { filename, bytes: Buffer.byteLength(json, "utf-8") };
}

const server = await createServer({
  root: ROOT,
  logLevel: "error",
  server: { middlewareMode: true, hmr: false },
  appType: "custom",
});

try {
  const [
    { workoutLibrary },
    { warmupLibrary },
    { workoutTaxonomy },
    { mealPlans },
    { mealSlots, createEmptyMealPlan },
    { basicFoodsDatabase },
    { iranianFoodsDatabase },
    { internationalFoodsDatabase },
    { gymFoodsDatabase },
    { supplementsDatabase },
  ] = await Promise.all([
    server.ssrLoadModule("/src/data/workoutLibrary.ts"),
    server.ssrLoadModule("/src/data/warmupLibrary.ts"),
    server.ssrLoadModule("/src/data/workoutTaxonomy.ts"),
    server.ssrLoadModule("/src/data/nutrition/mealPlans.ts"),
    server.ssrLoadModule("/src/data/nutrition/foodCatalog.ts"),
    server.ssrLoadModule("/src/data/nutrition/basicFoodsDatabase.ts"),
    server.ssrLoadModule("/src/data/nutrition/iranianFoodsDatabase.ts"),
    server.ssrLoadModule("/src/data/nutrition/internationalFoodsDatabase.ts"),
    server.ssrLoadModule("/src/data/nutrition/gymFoodsDatabase.ts"),
    server.ssrLoadModule("/src/data/nutrition/supplementsDatabase.ts"),
  ]);

  // Combine all food databases in the exact same order as foodSearch.ts,
  // deduplicating by id just in case.
  const seenFoodIds = new Set();
  const foodCatalog = [];
  for (const item of [
    ...basicFoodsDatabase,
    ...iranianFoodsDatabase,
    ...internationalFoodsDatabase,
    ...gymFoodsDatabase,
    ...supplementsDatabase,
  ]) {
    if (!seenFoodIds.has(item.id)) {
      seenFoodIds.add(item.id);
      foodCatalog.push(item);
    }
  }

  const defaultProgramTemplate = {
    id: "",
    name: "برنامه اصلی",
    startDate: "",
    active: true,
    workout: { days: [] },
    nutrition: {
      workout: createEmptyMealPlan("workout"),
      rest: createEmptyMealPlan("rest"),
    },
    settings: { autoRepeat: true },
  };

  const results = [
    writeJson("workout_library.json", workoutLibrary),
    writeJson("warmup_library.json", warmupLibrary),
    writeJson("workout_taxonomy.json", workoutTaxonomy),
    writeJson("meal_plans.json", { mealPlans, mealSlots }),
    writeJson("food_catalog.json", foodCatalog),
    writeJson("default_program.json", defaultProgramTemplate),
  ];

  console.log("Exported shared datasets to shared/data/:");
  for (const r of results) {
    console.log(`  - ${r.filename} (${(r.bytes / 1024).toFixed(1)} KB)`);
  }
  console.log(
    `Summary: ${workoutLibrary.length} workouts, ${warmupLibrary.length} warmups, ${foodCatalog.length} foods, ${mealSlots.length} meal slots.`,
  );
} finally {
  await server.close();
}
