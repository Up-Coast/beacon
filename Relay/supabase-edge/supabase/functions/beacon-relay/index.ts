// The Supabase Edge Function entry point. Everything it does is in relay.ts.

import { MAX_STORED_FILE_BYTES, ANSWERS, dependencies, type Dependencies, handle, loadConfig } from "./relay.ts";
import { loadSupabaseStoreConfig, storeInBucket } from "../beacon-private/private.ts";

/** Attached files wait here, private, until the pickup moves them to the board. */
const HELD_BUCKET = "beacon-held-files";
const HELD_BUCKET_SETTINGS = {
  public: false,
  file_size_limit: MAX_STORED_FILE_BYTES,
  allowed_mime_types: ["application/octet-stream"],
};

let deps: Dependencies | undefined;
let problem: string | undefined;
try {
  const env = (name: string) => Deno.env.get(name);
  deps = dependencies(loadConfig(env));
  try {
    deps.hold = storeInBucket(
      { ...loadSupabaseStoreConfig(env), bucket: env("HELD_BUCKET") || HELD_BUCKET }, fetch, HELD_BUCKET_SETTINGS);
  } catch (error) {
    console.error(`beacon-relay cannot hold attached files: ${error instanceof Error ? error.message : error}`);
  }
} catch (error) {
  problem = error instanceof Error ? error.message : String(error);
  console.error(`beacon-relay is not set up: ${problem}`);
}

Deno.serve((request) =>
  deps
    ? handle(request, deps)
    : new Response(JSON.stringify({ error: ANSWERS.unauthorized }), {
      status: 503,
      headers: { "Content-Type": "application/json" },
    })
);
