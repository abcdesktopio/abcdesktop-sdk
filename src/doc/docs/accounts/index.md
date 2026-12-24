# Accounts

The Accounts module generates the CSV used by k6 campaigns,
[E2E / BDD tests](../e2e/index.md) and other tools.
It selects OpenLDAP accounts, test accounts, or both.

## Usage

From the abcdesktop-sdk project root:

```sh
make accounts-build                # Build the production Python image
make accounts                      # Generate OpenLDAP accounts by default
make accounts ACCOUNT_TYPE=OpenLDAP
make accounts ACCOUNT_TYPE=Test
make accounts ACCOUNT_TYPE=all
make help -- -m accounts           # List production and test targets
```

`ACCOUNT_TYPE` defaults to `OpenLDAP`. The default output is
`target/accounts.csv`; set `ACCOUNTS_OUTPUT` to use another path. The file
contains passwords: do not commit or share it. The displayed output path is
relative to the project root, even for an absolute `ACCOUNTS_OUTPUT`.

Accounts targets use the shared Make logging functions. Set `LOG_LEVEL=0..5`
to control verbosity and `LOG_TIMESTAMP=1` to add timestamps. Start and
success messages are always shown.

See the [architecture](architecture.md) and
[tests and reports](tests.md) for details.
