// Appended to a disposable copy instead of starting the CLI. No real account or HTTP.
init_chatgpt_usage_service();
const fsFixture = await import("node:fs");
const fixtureRoot = fsFixture.mkdtempSync(process.env.HOME + "/quota-");
fsFixture.mkdirSync(fixtureRoot + "/providers");
const fixtureRecord = {
  id: "fixture", name: "openai", provider_type: "openai", provider_category: "byok",
  auth: {type: "oauth", access: "synthetic", expires: Date.now() + 3600000}
};
const fixturePath = getLocalProviderAuthPath(fixtureRoot);
let fixtureCalls = 0;
const fixtureOptions = {
  target: "local", storageDir: fixtureRoot, forceRefresh: true,
  fetch: async () => {
    fixtureCalls++;
    return Response.json({rate_limit: {
      primary_window: {used_percent: 28, limit_window_seconds: 18000},
      secondary_window: {used_percent: 41, limit_window_seconds: 604800}
    }});
  }
};
fsFixture.writeFileSync(fixturePath, JSON.stringify({version: 1, providers: {openai: fixtureRecord}}));
const fixtureDirect = await readChatGPTUsage(fixtureOptions);
if (fixtureDirect.error?.code !== "not_connected" || fixtureCalls !== 0)
  throw new Error("Review direct OAuth usage support before changing dashboard mode");
fixtureRecord.name = fixtureRecord.provider_type = "openai-codex";
const writeLegacyFixture = () => fsFixture.writeFileSync(fixturePath, JSON.stringify({
  version: 1, providers: {"openai-codex": fixtureRecord}
}));
writeLegacyFixture();
const fixtureQuota = await readChatGPTUsage(fixtureOptions);
if (!fixtureQuota.success || fixtureQuota.usage.primary?.usedPercent !== 28 ||
    fixtureQuota.usage.secondary?.usedPercent !== 41 || fixtureCalls !== 1)
  throw new Error("Quota fixture failed: " + (fixtureQuota.error?.code || "windows"));
fixtureRecord.auth = {type: "api", key: "not-needed"};
writeLegacyFixture();
const fixtureDenied = await readChatGPTUsage(fixtureOptions);
if (fixtureDenied.error?.code !== "not_connected" || fixtureCalls !== 1)
  throw new Error("Non-OAuth record used for quota");
