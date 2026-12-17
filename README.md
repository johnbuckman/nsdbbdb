# LMDB and Berkeley DB database driver for NaviServer

Release 0.4

This module provides embedded key/value storage for NaviServer, with support
for LMDB (Lightning Memory-Mapped Database) and Berkeley DB. Applications
access either backend through NaviServer's database pools and `ns_db` commands,
using a small command language for storing, retrieving and iterating over
key/value pairs.

For new installations, use LMDB: build with `LMDB=1` to produce `nsdblmdb.so`.
Berkeley DB remains available as an alternative for existing installations;
the default build produces `nsdbbdb.so`. The sections below describe installation
and configuration for both backends.

## Compiling and installing

Build against the LMDB or Berkeley DB library installed on your system.
Use `DBINCLUDE` and `DBLIB` to specify the include and library directories.
The module uses NaviServer's standard `Makefile.module`; set `NAVISERVER`
if NaviServer is installed somewhere other than `/usr/local/ns`.

`make install` also installs this README under `pages/doc/nsdblmdb/README.md`
for the LMDB build, or `pages/doc/nsdbbdb/README.md` for the Berkeley DB build,
relative to the NaviServer installation. Use `make install-module-docs` to
install only the documentation, with the same build options.

### LMDB

Build with LMDB (producing `nsdblmdb.so`):

```sh
make LMDB=1 DBINCLUDE=/opt/local/include DBLIB=/opt/local/lib/
make LMDB=1 DBINCLUDE=/opt/local/include DBLIB=/opt/local/lib/ install
```

### Berkeley DB

The following is a **historical MacPorts build example** for Berkeley DB
6.2.32 (`db62`), producing `nsdbbdb.so`. It is not a version recommendation
for new installations:

```sh
make DBINCLUDE=/opt/local/include/db62  DBLIB=/opt/local/lib/db62/
make DBINCLUDE=/opt/local/include/db62  DBLIB=/opt/local/lib/db62/ install
```

Oracle lists Berkeley DB 18.1 on its
[download page](https://www.oracle.com/database/technologies/related/berkeleydb-downloads.html).
The version jump from 6.2 to 18.1 reflects a numbering change: Oracle switched
to `year.release.build`, making 18.1.x the successor to 6.2.x (also called
12.2.6.2.x). See Oracle's
[18.1 release notes](https://download.oracle.com/otndocs/products/berkeleydb/html/changelog_18_1.html).
The example above does not establish compatibility of this driver with 18.1;
that version should be tested before deployment.

## Sample configuration for LMDB

```tcl
ns_section  ns/db/drivers {
    ns_param lmdb  nsdblmdb.so
}

ns_section  ns/db/pools {
    ns_param lmdb "LMDB (Lightning Memory-Mapped Database Manager)"
}

ns_section  ns/db/pool/lmdb {
    ns_param driver      lmdb

    ns_param home        /tmp
    ns_param delimiter   "\n"
    ns_param envflags    "nolock"
    ns_param debug        false
}
```

| Parameter | Description |
| --- | --- |
| `home` | Home directory for the database environment. |
| `delimiter` | Key/data delimiter in the `PUT` command; defaults to a newline (`\n`). |
| `envflags` | Environment flags: `nolock` disables locking. |
| `debug` | Displays debugging messages in the log. |

## Sample configuration for Berkeley DB

```tcl
ns_section  ns/db/drivers {
    ns_param bdb  nsdbbdb.so
}

ns_section  ns/db/pools {
    ns_param bdb "Berkeley DB"
}

ns_section  ns/db/pool/bdb {
    ns_param driver      bdb
    ns_param datasource  btree:/tmp/bdb.db
    ns_param home        /tmp
    ns_param delimiter   "\n"
    ns_param dbflags     "dup"
    ns_param envflags    "nolog,notxn"
    ns_param pagesize     0
    ns_param cachesize    0
    ns_param hfactor      0
    ns_param btminkey     0
    ns_param dbsync       true
    ns_param debug        false
}
```

| Parameter | Description |
| --- | --- |
| `datasource` | Path to the database file. Prefix with `btree:` or `hash:` to specify the database type, for example `hash:/tmp/db.db`. |
| `home` | Home directory for the database environment. |
| `delimiter` | Key/data delimiter in the `PUT` command; defaults to a newline (`\n`). |
| `dbflags` | Database file flags: `dup` allows duplicates. |
| `envflags` | Environment flags: `notxn` disables transactions; `nolog` disables logging/recovery; `nolock` disables locking; `noprivate` allows other processes to access the database. |
| `pagesize` | Size of the database page. |
| `cachesize` | Size of the memory cache. |
| `hfactor` | Approximate number of keys allowed in a bucket, determining when the hash table grows or shrinks. |
| `btminkey` | Minimum number of keys in a B-tree page. |
| `dbsync` | If true, every flush calls `db->sync` to flush pages to disk. |
| `debug` | Displays debugging messages in the log. |

## Query language

The driver provides the following commands.

### Bind variables

Starting with release 0.4, on NaviServer builds with the shared bind API,
`GET`, `PUT[/flags]`, and `DEL` accept scalar text via `-bindvars`,
`-binddict`, or `-bindset`. To check the active driver, use
`ns_db bindinfo $db -types` and look for `scalar` in the result.
With one of those options, write each key or value as a separate,
whitespace-delimited operand. Each operand can be a whole `:name`
placeholder or a bare literal consisting of ASCII letters, digits,
`_`, `.`, `+`, or `-` (with no consecutive hyphens). Bind values
containing spaces, quotes, delimiters, or other special characters.

```tcl
set key 123
set value [dict create name Alice age 25 local 1]
ns_db dml $db -bindvars {PUT 123 :value}
set row [ns_db 1row $db -bindvars {GET :key}]
ns_db dml $db -bindvars {DEL :key}
```

The configured `delimiter` is used only for the legacy `PUT` syntax
without binding options. With binding, the driver stores each operand
as text using the same encoding and terminating NUL as legacy writes.
Empty strings are supported; NULL, binary, and collection bindings are
not supported. A dict is stored as a single value without interpreting
its keys or contents.

### PUT

```text
PUT key\ndata
PUT/a key\ndata
PUT/d key\ndata
PUT/o key\ndata
PUT/ad key\ndata
PUT/ao key\ndata
PUT/do key\ndata
PUT/ado key\ndata
```

Adds or updates a key/data pair. The key and data are separated by a newline
(`\n`) by default; configure a different separator with the `delimiter` parameter.

The `PUT/flags` form accepts any combination of these flags:

| Flag | Berkeley DB flag |
| --- | --- |
| `a` | `DB_APPEND` |
| `d` | `DB_NODUPDATA` |
| `o` | `DB_NOOVERWRITE` |

Example:

```tcl
ns_db $db exec "PUT VA\nVirginia"
ns_db $db exec "PUT VT\nVermont"
ns_db $db exec "PUT NY\nNew York"
ns_db $db exec "PUT/a NY\nNew York City"
```

### DEL

```text
DEL key
```

Deletes a key/data pair.

Example:

```tcl
ns_db $db exec "DEL NY"
```

### GET

```text
GET key
```

Retrieves data for the specified key.

Example:

```tcl
set query [ns_db 0or1row $db "GET VA"]
set result [ns_set value $query 0]
```

### CURSOR

```text
CURSOR [key]
```

Retrieves all or matching records. If a key is supplied, the cursor starts at the nearest matching record greater than or equal to that key.

Example:

```tcl
set result ""
set query [ns_db select $db "CURSOR V"]
while { [ns_db getrow $db $query] } {
  set row ""
  for { set i 0 } { $i < [ns_set size $query] } { incr i } {
    lappend row [ns_set value $query $i]
  }
  lappend result $row
}
```

### BEGIN

```text
BEGIN
```

Starts a transaction.

With LMDB, `ns_db flush` discards the current result while leaving an
explicit transaction open. Use `ABORT` to roll it back explicitly.
Returning the handle to the pool still rolls back uncommitted changes.

Example:

```tcl
ns_db $db exec "BEGIN"
```

### COMMIT

```text
COMMIT
```

Commits a transaction.

Example:

```tcl
ns_db $db exec "COMMIT"
```

### ABORT

```text
ABORT
```

Aborts a transaction.

Example:

```tcl
ns_db $db exec "ABORT"
```

### COMPACT

```text
COMPACT
```

Compacts B-tree and Recno access method databases.

Example:

```tcl
ns_db $db exec "COMPACT"
```

### TRUNCATE

```text
TRUNCATE
```

Empties the database.

Example:

```tcl
ns_db $db exec "TRUNCATE"
```

## Debugging

Enable the `Debug(bdb)` severity:

```tcl
ns_logctl severity Debug(bdb) on
```

## Licensing

This project is licensed under the Mozilla Public License, v. 2.0.
A copy of the MPL can be obtained from https://mozilla.org/MPL/2.0/.

## Authors

- **Vlad Seryakov** — <vlad@crystalballinc.com>
- **Gustaf Neumann** — <neumann@wu-wien.ac.at>
