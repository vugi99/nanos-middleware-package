# Agent DevTools implementation plan

## Prerequisites
Retained observation spike and verified engine behaviors section 10.

## Steps
1. Probe WebUI enumeration and instance IDs using existing agent-tools before migration (UNVERIFIED).
2. Write Python protocol validation/correlation tests first; implement hex-encoded JSON console requests, bounded replies, and deadline polling anchored to current-session logs.
3. Implement middleware readiness and client WebUI handlers; migrate agent-tools handshake/tests. Verify fresh join and reload without agent-tools.
4. Implement scoped native Windows capture helper and CLI. PrintWindow capture, light CEF execution, native inspector support are VERIFIED by the retained spike. Process tree targeting is verified during integration.
5. Update NAT rules and runtime/package documentation. Run regression tests, current nanos-lint and live light/full checks.
6. Independent post-implementation review; fix findings and commit locally per configuration.

## Questions and Recommendations
None.
