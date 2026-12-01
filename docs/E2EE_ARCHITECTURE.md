# BRO messaging security model

Status: current chat messages are not end-to-end encrypted.

## Current message flow

- New text messages are sent and stored as `legacy_plaintext` in the Supabase
  `messages` table. The recipient sees the stored text as entered.
- Message content is readable by the Supabase service and its authorized
  operators. BRO must not describe current chat as end-to-end encrypted.
- The client uses each row's `content_format` when presenting messages.
  Plaintext is rendered verbatim, including text that happens to begin with
  `sig1:` or `sig2:`.
- Historical rows marked `signal_v1` contain Signal ciphertext from an earlier
  client design. The current client has no Signal receive/decryption path, so it
  displays an unavailable-message placeholder and never exposes the raw
  envelope as chat text.
- Historical ciphertext is not converted into plaintext. It may be unrecoverable
  without the original device session keys; no server-side decryption key or
  recovery mechanism exists.

## Historical Signal proposal

The former Signal Protocol design described in this document was a proposal, not
the current messaging implementation. The active send path is plaintext and the
database no longer requires Signal ciphertext for new messages. Do not rely on
the previous device-key, prekey, Double Ratchet, or E2EE deployment descriptions
as implemented capabilities.

Any future encrypted messaging project would need a separate approved design,
working client-side send and receive paths, migration and compatibility
decisions, and verified security claims before user-facing E2EE language could
be introduced.
