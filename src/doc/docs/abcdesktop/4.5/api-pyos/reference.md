# PyOS 4.5 endpoint inventory

This inventory records exposed methods in the inspected source, including
administrative and configuration-dependent methods. It does not assert that
they are enabled, reachable, or fully documented for every configuration.
Methods below are the effective source-level routing intent: controller
decorators and runtime configuration can further restrict a call.

The [API root](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/od.py)
is mounted at `/API`. Unless noted, user controller methods inherit `POST`;
exceptions and manager routing are identified below. Many operations require
JSON input even when the body has no meaningful fields.

## Root

| Path | Method | Purpose |
|---|---|---|
| `/API/version` | GET | Compatibility version response. |
| `/API/openapi` | GET | Reads `openapi.json` when enabled; otherwise returns an empty object. |
| `/API/healthz` | GET, POST | PyOS health response. The router also has its own `/healthz`. |

## Authentication

Source: [auth controller](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/auth_controller.py).

| Path suffix under `/API/auth/` | Method | Purpose |
|---|---|---|
| `getauthconfig` | POST | Client authentication configuration. |
| `auth` | POST | Authenticate and return a user token. |
| `prelogin` | GET, POST | Prelogin flow when configured. |
| `oauth` | GET | External provider callback. |
| `autologin` | POST | Form-based automatic login when enabled. |
| `logmein` | GET, POST | Configured implicit login flow. |
| `authorizedkeys` | GET | Configured authorized-key data. |
| `labels` | POST | Labels for the identified authentication context. |
| `buildsecret` | POST | Prepare credentials and issue an updated user token. |
| `login` | POST | Open a desktop for an authenticated user. |
| `refreshtoken` | POST | Refresh the user token. |
| `disconnect` | POST | End the authenticated session while keeping the desktop. |
| `logout` | POST | Request desktop removal and end the session. |

## Desktop and applications

Source: [composer controller](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/composer_controller.py).
These exposed methods inherit `POST`.

| Path suffix under `/API/composer/` | Purpose |
|---|---|
| `launchdesktop` | Open or reconnect a desktop and return connection information. |
| `refreshdesktoptoken` | Refresh the desktop token. |
| `getdesktopdescription` | Read a desktop description, subject to additional checks. |
| `getlogs` | Read desktop logs. |
| `getuserapplist` | List applications available to the user. |
| `ocrun` | Launch an application. |
| `list_applications_by_phase` | List applications in a requested phase. |
| `listcontainer` | List application containers. |
| `stopcontainer` | Request an application container stop. |
| `logcontainer` | Read application container logs. |
| `envcontainer` | Read application container environment. |
| `removecontainer` | Request application container removal. |
| `listsecrets` | List user secrets. |

## Core, profile and user

| Path | Method | Purpose |
|---|---|---|
| `/API/core/getkeyinfo` | POST | Return selected client configuration by provider key. |
| `/API/core/getmessageinfo` | POST | Retrieve pending user progress messages. |
| `/API/core/version` | POST | Read version information for an authenticated user. |
| `/API/store/set` | POST | Store a user profile value using `key` and `value`. |
| `/API/store/get` | POST | Read a user profile value using `key`. |
| `/API/store/getcollection` | POST | Read permitted history collections. |
| `/API/user/getlocation` | POST | Retrieve location for the authenticated context. |
| `/API/user/whoami` | POST | Retrieve identity information for the current context. |
| `/API/key/key` | GET | Return key information subject to controller restrictions. |
| `/API/accounting/metrics` | GET | Return accounting metrics, optionally as JSON. |

Sources: [core](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/core_controller.py),
[store](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/store_controller.py),
[user](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/user_controller.py),
[key](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/key_controller.py),
[accounting](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/accounting_controller.py).

## Manager

Source: [manager controller](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/manager_controller.py).
The controller allows multiple HTTP methods; the table identifies the methods
explicitly dispatched where applicable. Access and enabled operations depend
on the manager configuration. Some operations delete data or desktops.

| Path suffix under `/API/manager/` | Purpose or dispatched methods |
|---|---|
| `healtz` | Manager health result; spelling is `healtz` in source. |
| `echohttp` | GET or POST request diagnostics. |
| `buildapplist` | Refresh and return the application list. |
| `updateactivedirectorysite` | Refresh directory site and subnet data. |
| `garbagecollector` | Remove eligible desktops; options include `expirein`, `nodename`, `force` and `snapshot`. |
| `datastore/...` | GET, PUT, DELETE datastore operations. |
| `desktop/...` | GET or DELETE desktop operations. |
| `images` | GET or DELETE application images. |
| `image` | GET, PUT, POST, DELETE or PATCH a catalog image. |
| `ban/...` | GET, POST or DELETE ban entries. |
| `dry_run_desktop` | Build a sample desktop description using an authenticated context. |

### Manager path variants

The following paths are dispatched by the inspected controller, subject to
controller and datastore ACLs:

| Method and suffix under `/API/manager/` | Source-level operation |
|---|---|
| GET `datastore` | List configured databases. |
| GET `datastore/{database}` | List collections. |
| GET `datastore/{database}/{collection}` | Read a collection. |
| GET `datastore/{database}/{collection}/{kind}` | Filter by document kind. |
| GET `datastore/{database}/{collection}/{after-or-before}/{date}` | Filter by date. |
| GET `datastore/{database}/{collection}/after/{date}/before/{date}` | Filter by date interval. |
| PUT `datastore/{database}/{collection}/{key}` | Set a document value from the JSON body. |
| DELETE `datastore/{database}/{collection}` | Drop the collection. |
| DELETE `datastore/{database}/{collection}/{key}` | Delete an entry. |
| GET `desktop` | List desktops. |
| GET `desktop/{name}` | Describe a desktop. |
| GET `desktop/{name}/resources_usage` | Read desktop resource usage. |
| GET `desktop/{name}/{pod-or-container}` | List the corresponding applications. |
| GET `desktop/{name}/{pod-or-container}/{application}` | Describe an application. |
| GET `desktop/{name}/{pod-or-container}/{application}/resources_usage` | Read application resource usage. |
| DELETE `desktop/{name}` | Request desktop removal. |
| DELETE `desktop/{name}/{pod-or-container}/{application}` | Request application stop. |
| GET `ban/{collection}` | List bans. |
| GET `ban/{collection}/{name}` | Read one ban. |
| POST `ban/{collection}/{name}` | Add a ban. |
| DELETE `ban/{collection}` | Drop the ban collection. |
| DELETE `ban/{collection}/{name}` | Remove one ban. |

Date filters expect the format `YYYY-MM-DD HH:MM:SS`. The datastore controller
requires the corresponding `database_acl` permission in addition to the
manager's request checks. These are potentially destructive operations; do not
try them on a shared or production deployment without authorization.

For individual parameters, authorization checks and response shapes, consult
the linked controller. No live endpoint calls were made to validate this
inventory; see [scope](index.md#sources-and-scope).
