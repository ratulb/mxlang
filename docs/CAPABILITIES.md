# Capabilities in mxlang

A capability is a named permission. Capabilities answer one question:

> May this operation run in this environment?

They do not answer *which document* or *which peer*. Those are resource grants
and identity, covered later.

## The flags

The standard vocabulary lives in `mxlang/capability.mojo`:

```mojo
comptime CAP_PURE = 1
comptime CAP_READ = 2
comptime CAP_WRITE = 4
comptime CAP_EXEC = 8
comptime CAP_NET = 16
comptime CAP_IPC = 32
```

Each value is a power of two, so each one sets exactly one bit:

| Capability | Binary | Decimal |
|---|---:|---:|
| `PURE` | 000001 | 1 |
| `READ` | 000010 | 2 |
| `WRITE` | 000100 | 4 |
| `EXEC` | 001000 | 8 |
| `NET` | 010000 | 16 |
| `IPC` | 100000 | 32 |

Think of each capability as a switch. A number is just a row of switches: on
or off.

The advantage of bit flags is that a single integer can carry a whole set of
permissions:

```mojo
comptime CAP_ALL = CAP_PURE | CAP_READ | CAP_WRITE | CAP_EXEC | CAP_NET | CAP_IPC
```

`|` is bitwise OR: it turns on every switch present in either side.

```text
CAP_ALL = 1 | 2 | 4 | 8 | 16 | 32 = 63 = 111111
```

## The check

Permission checking is one function:

```mojo
def caps_allows(required: Int, allowed: Int) -> Bool:
    return (required & allowed) == required
```

`&` is bitwise AND: it keeps only the switches that are on in *both* sides.

### Allowed

Suppose a tool requires `READ | WRITE`:

```text
required = READ | WRITE = 2 | 4 = 6 = 000110
```

And the environment allows `READ | WRITE | NET`:

```text
allowed  = READ | WRITE | NET = 2 | 4 | 16 = 22 = 010110
```

Then:

```text
required & allowed = 000110 = 6
```

The result equals `required`, so permission is granted.

### Denied

Now suppose the environment only allows `READ`:

```text
allowed = READ = 2 = 000010
```

Then:

```text
required & allowed = 000010 = 2
```

`2` is not equal to `required` (`6`), so permission is denied. The environment
does not possess every capability the operation asked for.

So the function is simply: *does the environment have all the switches this
operation requires?*

## Where the check runs

The same predicate is used at several boundaries:

- **Load/validate:** an invokable declares its `CAPS`; the registry's
  `allowed_caps` must contain them (`mxlang/target_invoke.mojo`).
- **Effect emission:** a tag or native that needs a capability checks the
  machine's policy before parking an effect.
- **Scheduler:** behavior, endpoint, invoke, and DB grants are checked against
  the actor's allowed set (`mxcore/mxcore/actors.mojo`).
- **Host boundary:** the service manifest, DB schema/document grants, and HTTP
  peer identity are checked again where I/O actually happens.

Defense in depth is intentional: a mistake at one layer should not become real
I/O at the next.

## Who owns what

- **`mxlang`** owns the vocabulary: names, bits, the set type, and the
  predicate (`mxlang/capability.mojo`).
- **The assembly host** (`mxhost`, `mxrun`, tests) owns policy: which
  capabilities are granted in this run or for this service.
- **Extensions** register extra names. For example, a DB extension adds
  `db-read` and `db-write`.
- **`mx-http`** owns transport identity (bearer tokens, node names). The host
  maps an authenticated peer to a capability grant; a token is not itself a
  capability.
- **`mxdb-pg`** owns resource-level DB grants (which schema, which document).
  A DB grant refines `db-read`/`db-write`; it does not replace them.

## How to extend it, and where

1. **Register the name in the capability table** in
   `mxlang/capability.mojo`, or in the extension's own `CapabilitySet` if it
   must not live in core. Pick the next unused power of two. The standard set
   uses `1..32`, so `64` is the next free bit:

   ```mojo
   var caps = standard_capabilities()
   caps.add(Capability("db-read", 64))
   caps.add(Capability("db-write", 128))
   var mask = caps.mask_from_text("read,db-read")
   ```

2. **Never redefine or rename a standard bit.** One name means one bit across
   the whole system.

3. **Declare the requirement where the operation lives.** An invokable sets
   `comptime CAPS`; a tag declares its needs in its `OpSpec`; an effect kind
   implies its capability.

4. **Add the name to host policy parsing.** CLI `--allow`, the service
   manifest, actor/endpoint declarations, and DB grants must all use the same
   parser (`parse_capability_mask`) or the same table.

5. **Inject the resulting mask centrally.** Construct the policy once at the
   assembly boundary and pass it down through `Registry`, `Program`,
   `Machine`, `Scheduler`, and `Host`. Do not let a component read a global
   constant or build its own table.

6. **Add both tests:** one where the capability is granted and the operation
   succeeds, and one where it is missing and the operation is denied.

`tests/test_capability.mojo` shows the current pattern, including extension
registration.

## Current limits and direction

Today the standard bits are compile-time constants, and `mxcore` still has a
parallel set of `CAP_*` constants beside its bundled kernel. The target
(documented in `mxcore/docs/VISION.md` §0.2.8 and §2.1.9) is:

- source, manifests, policy, and snapshots use **names**;
- bits are assigned deterministically at freeze and appear only in frozen
  tables and masks;
- the capability table is fingerprinted with the program/native tables;
- one injected policy governs every participant;
- child grants may narrow but never widen a parent grant;
- unknown or unprovided names are explicit errors, never silently inert bits.

## Rules of thumb

- A capability is not a resource grant. `db-read` says you may read a DB; the
  schema/document grant says which one.
- A capability is not identity. A bearer token authenticates a peer; the host
  then decides what that peer may do.
- Granting a capability does nothing unless some invokable or effect requires
  it. Prefer rejecting an unprovided capability over accepting an inert one.
- Default to least privilege. `--allow all` is for tests and development.
- `CAP_ALL` covers the standard flags only. A table's `"all"` covers whatever
  is registered in that table, extensions included.
