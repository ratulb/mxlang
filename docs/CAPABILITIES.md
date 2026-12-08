# Capabilities in mxlang

A capability is a named permission. Capabilities answer one question:

> May this operation run in this environment?

They do not answer *which document* or *which peer*. Those are resource grants
and identity, covered later.

## Names, not bits

A capability is just a name (`pure`, `read`, `write`, `exec`, `net`, `ipc`,
`db-read`, `actor-send`, ...). `mxlang/capability.mojo` owns the type and the
standard vocabulary:

```mojo
struct Capability:
    var name: String

def standard_capabilities() raises -> CapabilitySet:
    # pure, read, write, exec, net, ipc
```

Providers declare names; nobody assigns numbers by hand. Standard capabilities
are registered exactly like extension ones.

## When bits appear

Bits are assigned once, deterministically, when a registry freezes:

1. collect every declared name (standard + every extension);
2. sort the names;
3. give position `i` the dense bit `1 << i`.

`freeze_capabilities(declared, policy)` returns a `FrozenCapabilities` holding
the sorted names, their bits, and the allowed mask. Two registries that declare
the same names get the same assignment, regardless of declaration order.

`NativeSpec.caps` carries the names a native requires, and
`FrozenRegistry.allowed_caps` is the frozen assignment plus policy. The kernel
never sees a `CAP_*` constant.

## The check

Permission checking is containment:

```mojo
def allows(self, required: Int) -> Bool:
    return (required & self.allowed) == required
```

At authoring boundaries (policy text, manifests, grants) the check is name
containment: every required name must be present in the allowed set. Inside a
frozen table the same question is asked with bits. Both are the same
predicate; `all` means "every declared capability".

Unknown names fail closed: a native that requires an undeclared name, or a
policy that names one, is a hard error at freeze.

## Where the check runs

- **Load/validate:** an invokable declares its `CAPS`; the frozen
  `allowed_caps` must contain them (`mxlang/target_invoke.mojo`).
- **Effect emission:** a tag or native that needs a capability checks the
  machine's frozen policy before parking an effect.
- **Scheduler:** behavior, endpoint, invoke, and DB grants are checked against
  the actor's allowed set (`mxcore/mxcore/actors.mojo`).
- **Host boundary:** the service manifest, DB schema/document grants, and HTTP
  peer identity are checked again where I/O actually happens.

Defense in depth is intentional: a mistake at one layer should not become real
I/O at the next.

## Who owns what

- **`mxlang`** owns the vocabulary: names, the set type, the deterministic
  assignment, and the predicate (`mxlang/capability.mojo`).
- **The assembly host** (`mxhost`, `mxrun`, tests) owns policy: which
  capabilities are granted in this run or for this service.
- **Extensions** declare extra names. For example, a DB extension declares
  `db-read` and `db-write`.
- **`mx-http`** owns transport identity (bearer tokens, node names). The host
  maps an authenticated peer to a capability grant; a token is not itself a
  capability.
- **`mxdb-pg`** owns resource-level DB grants (which schema, which document).
  A DB grant refines `db-read`/`db-write`; it does not replace them.

## How to extend it, and where

1. **Declare the name** in the provider's own `CapabilitySet`:

   ```mojo
   def db_capabilities() raises -> CapabilitySet:
       var caps = CapabilitySet()
       caps.add(Capability("db-read"))
       caps.add(Capability("db-write"))
       return caps^
   ```

   The embedding registry registers it (`reg.register_capabilities(...)`).
   Never pick a bit yourself; the bit depends on the whole declared set.

2. **One name means one capability** across the whole system. A duplicate
   inside one declaration set is rejected.

3. **Declare the requirement where the operation lives.** An invokable sets
   `comptime CAPS: StaticString = "read"`; a tag checks its need through
   `TagCtx.allowed_caps`.

4. **Add the name to host policy parsing.** CLI `--allow`, the service
   manifest, actor/endpoint declarations, and DB grants must all use the same
   name vocabulary.

5. **Inject the resulting policy centrally.** Construct it once at the
   assembly boundary and pass it down through `Registry`, `Program`,
   `Machine`, `Scheduler`, and `Host`. Do not let a component read a global
   constant or build its own table.

6. **Add both tests:** one where the capability is granted and the operation
   succeeds, and one where it is missing and the operation is denied.

`tests/test_capability.mojo` covers the assignment and
`tests/test_extension_faults_caps.mojo` covers per-tag denial.

## Persistence and compatibility

Capability names are the only stored form: service manifests carry
`caps="read,write"` attributes, and snapshots/durable rows store unit content
hashes and node ids, never a capability integer. The frozen assignment is
rebuilt from names on every boot, so no old bit value is ever reinterpreted.
If a future store needs a mask, it must store names or a versioned,
deterministic mapping.

## Current limits and direction

- Names are global and reserved; a host either supports a name or rejects it
  explicitly.
- The assignment is local to each frozen registry. Two registries agree only
  if they declare the same names.
- Source, manifests, policy, and snapshots use **names**; bits appear only in
  frozen tables and masks.
- One injected policy governs every participant; child grants may narrow but
  never widen a parent grant.

## Rules of thumb

- A capability is not a resource grant. `db-read` says you may read a DB; the
  schema/document grant says which one.
- A capability is not identity. A bearer token authenticates a peer; the host
  then decides what that peer may do.
- Granting a capability does nothing unless some invokable or effect requires
  it. Prefer rejecting an unprovided capability over accepting an inert one.
- Default to least privilege. `--allow all` is for tests and development.
- `"all"` covers whatever is declared in that registry, extensions included.
