# Accounts architecture

```mermaid
flowchart LR
    LDAP[OpenLDAP CSV] --> Generator[Python generator]
    XLSX[Test XLSX workbook] --> Generator
    Generator --> CSV[Accounts CSV]
    CSV --> K6[k6 campaigns]
```

`ACCOUNT_TYPE` selects `OpenLDAP`, `Test`, or `all`. The OpenLDAP CSV is
`src/main/modules/accounts/resources/accounts.csv`. The test workbook is in `vault/` and is
mounted only for `Test` or `all`. The `generate-accounts.py` command-line
interface uses the corresponding `--account-type` values.

The generator writes the `type`, `domaine`, `userid`, and `password` columns.
It skips duplicates, keeping the first occurrence, and warns about test accounts
without passwords.

The `accounts` target first writes to a temporary file, then moves it to the
destination on success. A generation failure preserves the existing output.

## Python image

The production image uses `src/main/modules/accounts/docker/Dockerfile.python` and
installs dependencies from `src/main/modules/accounts/requirements.txt`. That file is
currently empty because the generator uses only the Python standard library.
The Accounts build context excludes the generator and resources; they are
mounted at runtime rather than copied into the image.
`make accounts` reuses the image when it exists and builds it otherwise. Run
`make accounts-build` after changing dependencies to rebuild the image.
