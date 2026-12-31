# Contributing

Thanks for considering a contribution to bloodflow.

## Development setup

1. Install [Blood](https://github.com/anomalyco/blood) 0.0.28 or newer (`curl -fsSL https://blood-lang.org/install.sh | sh`).
2. Clone the repository and fetch dependencies:

   ```sh
   blood pkg fetch
   blood check
   blood test
   blood build --release bloodflow.main -o bloodflow
   ```

3. Run the benchmark (optional):

   ```sh
   python3 bench/bench.py --binary ./bloodflow --connections 500 --ticks 150
   ```

## Ground rules

- Keep the layered architecture: `engine.blood` and `state.blood` stay I/O-free; disk access lives in `storage.blood`; network I/O in `poller.blood`; HTTP handling in `api.blood`; `main.blood` only wires things together.
- Never let a load failure lead to overwriting a snapshot. Unknown/unreadable content must fail closed.
- Any change to the snapshot format must bump the `V` version row and remain able to load the previous format.
- Add or update tests for behavior changes (`blood test` must pass) and keep `blood check` clean.
- Update `README.md`, `README.zh-CN.md`, and `docs/ARCHITECTURE.md` when behavior, flags, API or storage format changes. README benchmark numbers should be re-measured, not estimated.
- Keep `bloodflow` dependency-light. New dependencies need a clear justification.

## Commit and PR style

- Small, focused commits with a clear subject (`feat:`, `fix:`, `docs:`, `refactor:`, `test:`).
- One logical change per pull request; include a short "what changed / why / how tested" section.
- Do not commit real controller URLs with secrets, tokens, subscription links, webhook keys or traffic databases (`*.tsv`, `*.alert`, `*.bak`, `*.lock` are git-ignored).

## Reporting bugs

Please include:

- bloodflow version/commit and Blood compiler version (`blood --version`)
- OS / architecture
- exact command and flags used (redact addresses/tokens)
- relevant log lines or `report` output
- whether it reproduces with a local mock controller (`bench/mock_controller.py`)
