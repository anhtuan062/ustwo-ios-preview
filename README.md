# Lexora MVP 1

Lexora is a private English–Vietnamese notebook for iPhone, built with SwiftUI and SwiftData. The MVP includes quick capture, a local library, senses, sentences, examples, pronunciation, images, and on-demand enrichment. It does not include an AI Tutor.

## Project files

- `lexora/` — iOS app, tests, XcodeGen project, and setup/install guide.
- `backend/` — FastAPI service and APIVN-compatible model adapter.
- `Lexora-MVP1-Prompt.md` — official MVP 1 specification.
- `.github/workflows/lexora-ios.yml` — iOS simulator tests and unsigned IPA build on macOS.

## Build the iPhone app

Push the source to GitHub, then open **Actions → Lexora iOS verification and unsigned IPA → Run workflow**. After a successful run, download the `Lexora-v1.0.0-unsigned-ipa` artifact and follow the SideStore instructions in [`lexora/README.md`](lexora/README.md).

## Backend

Use [`backend/.env.example`](backend/.env.example) as the template. Keep `backend/.env` on the server or development machine; it is ignored by Git and must not be committed. The iPhone app needs the backend's trusted HTTPS URL and the matching device token. Setup details are in [`lexora/README.md`](lexora/README.md).

## Backend tests

From `backend/`, run `python -m pytest tests -q` in the project's virtual environment.
