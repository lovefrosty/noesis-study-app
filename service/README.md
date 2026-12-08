# Funded tutor relay

Each tester gets a private invite for one HTTPS relay. The iPad saves the credential in its device-only Keychain. Importing an invite and checking the connection are free. Opening a notebook, writing, exporting, and using a system voice work locally. A live tutor turn sends the selected problem, one cropped image, recent turns and any attached excerpt. Optional observation sends changed selections. Choosing Coral or Onyx sends reply text to OpenAI for AI-generated speech. The relay stores credential hashes, revocations, usage dates, call counts and reserved cents in SQLite. Notebook pages, transcripts, audio and request bodies stay out of the relay database. Provider retention depends on the account's API agreement. [OpenAI data controls](https://developers.openai.com/api/docs/guides/your-data)

## Configure the host

Use Node 22.13 or later. Install the pinned dependencies with `npm ci` at the repository root. Run one service process on a host with a persistent local disk. Keep its state directory private to the service account (mode 0700). Inject the existing API key through the host's secret manager. Keep secrets outside the checkout, app bundle, invite links, shell history and proxy logs.

| Setting | Value supplied by the operator |
| --- | --- |
| `OPENAI_API_KEY` | Server-side project key for the funded pilot |
| `NOESIS_AGENT_MODEL` | Image-capable Responses model authorized for that project |
| `NOESIS_LEDGER` | Absolute path on persistent storage, e.g. `/var/lib/noesis/usage.sqlite` |
| `NOESIS_TESTER_DAILY_CALLS` | Maximum combined tutor, observation and speech calls per tester per UTC day |
| `NOESIS_TESTER_CAP_CENTS` | Maximum cumulative reservations per tester credential over this pilot |
| `NOESIS_PILOT_CAP_CENTS` | Maximum cumulative reservations across all testers over this pilot |
| `NOESIS_TURN_RESERVE_CENTS` | Conservative whole-cent reservation for one full tutor or observation call |
| `NOESIS_SPEECH_RESERVE_CENTS` | Conservative whole-cent reservation for one full speech request |
| `NOESIS_PORT` | Optional loopback port, default 8789 |

Review current rates for your exact model. Set each reservation to **at least** the worst-case charge for its bounded input and output, rounded up to whole cents. Text turns allow eight history messages of 1,900 characters each, a 1,500-character problem, 2,000-character instruction, a bounded reference and three evidence snippets, one low-detail image up to 200,000 bytes, the tutor's instructions and up to 1,800 output tokens. Account for UTF-8 expansion, image processing, reasoning and model-specific rates. Speech accepts up to 4,096 UTF-16 units of text per request. Use a conservative speech reserve covering the longest permitted audio output under the selected provider model's limits. If you cannot price speech conservatively, disable funded speech with `NOESIS_REMOTE_SPEECH=off` and leave system voices enabled. Set a positive integer for each limit, including the speech reservation. A dedicated project, usage alerts and independent billing checks help detect pricing changes. [API pricing](https://openai.com/api/pricing/) [Responses streaming](https://developers.openai.com/api/docs/guides/streaming-responses) [Speech synthesis](https://developers.openai.com/api/docs/guides/text-to-speech)

Reservations are committed atomically before provider work. Retries and calls interrupted after dispatch each keep their reservation. Paid calls stop at the first daily, tester or pilot ceiling reached. The ledger measures reserved usage. Provider invoices establish actual charges. Caps survive service restarts. Raising a cap or replacing the ledger changes the authorized allowance. Store encrypted backups and restore with SQLite's backup command, including recent reservations and revocations. Reissuing an invite creates a new per-credential allowance and still consumes the shared pilot allowance.

Start the process under the service account with the environment above.

```sh
npm run tutor
```

Expose the loopback listener through a same-host reverse proxy with a valid HTTPS certificate. For example, point your hostname to the host and use a Caddyfile with the corresponding hostname.

```caddy
tutor.example.org {
    reverse_proxy 127.0.0.1:8789 {
        flush_interval -1
    }
}
```

Keep the Node port bound to loopback. Configure the edge and observability tools to omit Authorization headers and request/response bodies. A private network HTTPS proxy is also suitable for an owner trial. The iPad must be able to resolve and reach the HTTPS hostname. For a legacy Anthropic-only deployment, configure `ANTHROPIC_API_KEY` and optionally `ANTHROPIC_MODEL` with the same funding controls. OpenAI takes priority when both provider keys are present.

## Enroll one iPad

Under the same host service account, set `NOESIS_LEDGER` to the live database and prepare a private folder outside the checkout. Issue one invite per tester. The command writes the credential to a new 0600 file and prints only its revocation ID.

```sh
node service/authorize.mjs issue https://tutor.example.org /private/invites/tester-01.json
```

1. Privately deliver that file directly to its tester. Possession permits use of the tester allowance. Record the printed revocation ID privately.
2. In **Tutor connection**, tap **Open private invite…**. Check that the displayed service address matches the one the operator supplied, then tap **Connect tutor**. After connecting, reopen the study page. The invite can now be deleted from Files.
3. On the same inserted practice page, write a line, select the work and ask for one hint. Enable **Speak replies** when wanted. Choose a system voice for local speech or Coral/Onyx for hosted speech. Write through the spoken reply, then tap Stop or test the optional **Stop when I speak** control.
4. To remove access, run `node service/authorize.mjs revoke REVOCATION_ID` under the same account. Future requests from that credential immediately receive HTTP 401. A request already dispatched can complete. Other testers keep their connections. Legacy `NOESIS_TESTER_HASHES` credentials are supported and a persisted revocation takes precedence.

For a spend-free preflight, run `node --test Tests/tutor-service.test.mjs`. It uses synthetic images and fake providers. A live acceptance run requires a configured budget, a verified HTTPS address, a freshly enrolled physical iPad, an actual tutor turn and audible playback.
