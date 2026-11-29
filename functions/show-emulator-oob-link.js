'use strict';

// Developer QA helper. It is hard-pinned to the local Auth Emulator and has no
// production endpoint or Admin credential path.
async function main() {
  const email = process.argv[2]?.trim().toLowerCase();
  if (!email) throw new Error('Usage: npm run emulator:oob-link -- <synthetic-email>');
  const endpoint = 'http://127.0.0.1:9099/emulator/v1/projects/demo-dormease/oobCodes';
  const response = await fetch(endpoint);
  if (!response.ok) throw new Error(`Auth Emulator returned HTTP ${response.status}.`);
  const payload = await response.json();
  const matches = (payload.oobCodes || []).filter((item) =>
    String(item.email || '').toLowerCase() === email &&
    item.requestType === 'PASSWORD_RESET');
  const latest = matches[matches.length - 1];
  if (!latest?.oobLink) throw new Error('No password setup/reset link found for that email in demo-dormease.');
  console.log(latest.oobLink);
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
