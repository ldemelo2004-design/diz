# Verification evidence — 2026-12-06
## Local deterministic unit tests
Node v22.16.0; node --test tests/*.test.mjs: 6 tests, 6 pass, 0 fail. Local source Git blob hashes match remote branch: domain.mjs d930052bcc6706990e020f12f6dacdbdccb6184a; domain.test.mjs a7dcaf2f1b6bd3159c1fc89d02764e77542b2feb. Age boundary, filter validation, revision ordering, minimization predicate, deadline calculation, URL/ref match. These are helper tests, not end-to-end regression passes.

## GitHub Actions
Application source commit 564050ffb5a4c96439b95530e103c77697a88afa.
Run https://github.com/ldemelo2004-design/diz/actions/runs/47685261511 (run 3, job 146195227921) reported completed/success. Steps individually reported success: npm test, npm install --ignore-scripts --no-audit --no-fund, npm run typecheck, npm run build. No lockfile or dependency audit evidence. No browser visual comparison, SQL execution, RLS tests, E2E tests, physical devices, TURN, or production preview. Full R01–R36 scenarios remain NOT RUN. No release gate certified.