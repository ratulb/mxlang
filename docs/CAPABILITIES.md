# Capabilities in mxlang

A capability is a permission an operation must have to run. It is a name —
`pure`, `read`, `write`, `db-read` — and it answers one question: *may this
operation run in this environment?*

A capability does not say *which* document, file, or peer. Which document a
program may read and which peer it may talk to are separate, host-side grants
that refine a capability; they do not replace it. A token or identity is also
not a capability: the host authenticates a peer, then decides which
capabilities that peer gets.

Three terms carry the whole model:

| Term | Meaning |
|---|---|
| **declared** | a name some provider registered (`CapabilitySet`) |
| **policy** | the names this run grants (`CapabilitySet`, parsed from text) |
| **frozen** | the assignment `freeze()` computed: sorted names, one dense bit each, and the allowed mask |

Names are the only form that moves between components. Bits exist only inside
a frozen registry, at run time.

## Names

The standard vocabulary is six names, declared in
`mxlang/capability.mojo` by `standard_capabilities()` exactly like an
extension's:

| Name | Usual meaning |
|---|---|
| `pure` | no host access needed (pure computation; also the `mxrun` default) |
| `read` | read from the host (files, environment) |
| `write` | write to the host |
| `exec` | run host code |
| `net` | network access |
| `ipc` | inter-process / actor messaging |

`exec`, `ipc` and `net` are declared vocabulary for hosts: no built-in
native or tag requires them today.

Extensions declare more names the same way: the DB provider declares
`db-read` and `db-write` (`DB_READ_NAME`, `DB_WRITE_NAME` in
`mxlang/extensions/db_tags.mojo`), the actor provider declares `actor-send`
(`ACTOR_SEND_NAME` in `mxlang/extensions/actor_tags.mojo`).

Rules for declaring:

- Nobody assigns a bit by hand. A provider adds names to a `CapabilitySet`;
  bits are computed at freeze.
- A duplicate inside one declaration set is a hard error
  (`CapabilitySet.add` raises). The same name arriving from two providers is
  not an error: it is one global capability with one bit.
  `Registry.register_capabilities` unions declarations.
- Standard names are registered like any provider's:
  `target_authoring_registry()` registers `standard_capabilities()`.

## Bits at freeze

`Registry.freeze()` calls
`freeze_capabilities(declared_caps, allowed_caps)`. It:

1. sorts the declared names;
2. rejects duplicates;
3. gives the name at position `i` the bit `1 << i`;
4. rejects any policy name that was never declared;
5. sets the allowed mask from the policy (`all` → every declared bit).

Two registries that declare the same names get the same bit assignment,
whatever the declaration order (`tests/test_capability.mojo` checks this).

Worked example — standard six declared, policy `pure,read`:

| Name (sorted) | Bit |
|---|---:|
| `exec` | 1 |
| `ipc` | 2 |
| `net` | 4 |
| `pure` | 8 |
| `read` | 16 |
| `write` | 32 |

Allowed mask = `8 | 16 = 24`. The result is a `FrozenCapabilities` (`names`,
`bits`, `allowed`), held by `FrozenRegistry.allowed_caps`. There are no
kernel `CAP_*` constants; the seam guard rejects them.

Freeze also fails closed on requirements: a native whose `caps` name a
capability nobody declared is a hard error (`Registry.freeze` checks each
native against the frozen names). An undeclared name is never an inert grant.

## The check

On a frozen registry the check is bit containment:

```mojo
def allows(self, required: Int) -> Bool:
    return (required & self.allowed) == required
```

`allows_name(name)` and `allows_names(names)` are the same test by name.
One difference from a plain boolean: asking a frozen registry about an
*undeclared* name raises instead of returning `False`
(`bit_for` raises `capability: unknown '...'`).

On a plain `CapabilitySet` (policy text, host code) the same predicate is
name containment: `capabilities_allow(required, allowed)` is `True` iff every
required name is in the allowed set. Policy text is parsed by
`capability_policy(spec)`:

- `"pure,read"` — those names (duplicates in the text raise);
- `"none"` (or empty) — grants nothing;
- `"all"` — sets `allow_all`: every capability declared in the frozen table
  is allowed, extensions included (`mask_for_set` expands it to all bits).

## Where the check runs

| Stage | Site | Failure when denied |
|---|---|---|
| Freeze | `freeze_capabilities`; `Registry.freeze` native-capability check | hard error at build time |
| Load | `INVOKE_STATIC` validate: `ctx.allowed_caps.allows_names(ctx.native_caps(id))` (`mxlang/target_invoke.mojo`) | `static` error at load |
| Run (in the machine) | `INVOKE_STATIC` exec re-checks → `denied:`; DB tags check `db-read`/`db-write`, actor tags check `actor-send`, via `ctx.allowed_caps.allows_name(...)` in `exec` | `denied` fault |
| Host dispatch | `InvokeHandler.handle` re-checks (`capabilities_allow`) before invoking (`mxlang/runner.mojo`) | `resume_fault("denied", …)`; the machine faults |
| Host boundary | `NativeCtx(root)` confines filesystem natives to a root directory (absolute paths accepted only when their real path stays inside the root) | `denied:` native error, surfaced as a fault |

Checks repeat at each layer on purpose: a mistake at one layer must not
become real I/O at the next.

## Granting capabilities

Policy enters once, at the registry, before freeze:

```mojo
from mxlang import capability_policy, embedding_authoring_registry

var registry = embedding_authoring_registry()
registry.allowed_caps = capability_policy("pure,read")
var frozen = registry.freeze()
```

The frozen mask then reaches tags through `Program.frozen` and `TagCtx`.
Components do not build capability tables of their own and do not read
globals.

`mxrun` is the same mechanism from the CLI — `--allow` takes policy text,
default `pure`:

```bash
pixi run mxrun examples/hello.xml --data examples/hello_data.xml --allow pure,read
```

Merging registries intersects policy: `merge_registries`
(`mxlang/composition.mojo`) sets the merged `allowed_caps` to
`intersect_capabilities(a, b)` — a capability survives only if both sides
grant it. Merging never widens a grant.

## Extending capabilities

1. **Declare the name** in the provider's own `CapabilitySet`, and register
   it in the provider's `register()`:

   ```mojo
   def my_capabilities() raises -> CapabilitySet:
       var caps = CapabilitySet()
       caps.add(Capability("my-cap"))
       return caps^
   ```

   ```mojo
   reg.register_capabilities(my_capabilities())
   ```

   (The DB provider does exactly this with `DB_READ_NAME`/`DB_WRITE_NAME`.)

2. **Declare the requirement where the operation lives.** An invokable sets
   `comptime CAPS: StaticString = "read"` — `native_spec()` splits it into
   `NativeSpec.caps` names. A tag checks at run time with
   `ctx.allowed_caps.allows_name("my-cap")` (or `allows_names([...])`),
   raising a `denied:` error when the bit is absent.

3. **Use the same name in host policy.** `capability_policy("my-cap")`,
   `--allow my-cap`, manifests — one vocabulary. A policy name nobody
   declared fails freeze, by design.

4. **Add both tests:** granted → the operation succeeds; not granted → it is
   denied. `tests/test_capability.mojo` covers assignment and policy;
   `tests/test_extension_faults_caps.mojo` covers per-tag denial.

## Persistence and limits

- **Stored forms use names or hashes, never masks.** Source and policy text
  carry names. Snapshots store no capability names and no mask integers:
  they store fingerprints (a hash over native names, their required names,
  and the mask), and restore rebuilds the registry from names and compares
  the recomputed fingerprint — mismatch fails closed (DESIGN §11).
- **The assignment is local to one frozen registry.** Two registries agree
  on bits only if they declare the same names. Bits computed in one program
  must never be persisted and reinterpreted in another.
- **Granting is opt-in.** A capability does nothing unless an invokable or
  tag requires it, and requiring an undeclared name is an error, not a
  silent no-op.
- **Default to least privilege.** `mxrun` defaults to `pure`. `--allow all`
  is for tests and development.
