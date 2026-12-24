# Changelog

## 0.2.0

### Changed

- Requires Elixir 1.17+ and Erlang/OTP 27+ (was Elixir 1.16+ and OTP 26+).
  The test suite's Cowboy 2.20 needs cowlib 2.21, which doesn't compile on
  OTP 26, and Elixir 1.16 doesn't run on OTP 27.
- Requires Req 0.7 (was 0.5). Req before 0.6.1 decoded compressed and archive
  response bodies without a size limit (CVE-2026-49755). All dependencies are
  updated to their latest stable releases.
- Retries use Req's default backoff: about 1 s, then 2 s, with jitter (was
  0.5 s, then 1 s). A 429 or 503 response with a `Retry-After` header still
  waits as long as the header asks. Req 0.7 ignores that header when a client
  sets its own delay, so this client no longer sets one.
- `list_all/2` and `Client.list_paginated/3` fetch 100 items per request (was
  Stripe's default of 10), so reading a long list takes 10 times fewer
  requests. Pass `limit` to change the page size.
- With `ending_before`, `list_all/2` returns items in chronological order, like
  Stripe's own libraries.

### Fixed

- POST requests now send an `Idempotency-Key` header. Transient failures are
  retried automatically, and without a key a retried POST could create a
  duplicate refund or checkout session. The key is generated per call; pass
  `idempotency_key:` to supply your own.
- Parameters set to `nil` are omitted instead of being sent as the string
  `"nil"`. Send `""` to unset a field in Stripe.
- Resource IDs are URL-encoded in request paths, so an ID can't escape its
  resource path. A `nil` or empty ID raises `ArgumentError` instead of
  silently turning a retrieve into a list request.
- `Subscription.cancel(id, %{cancel_at_period_end: true})` now schedules the
  cancellation through a subscription update. Stripe's cancel endpoint doesn't
  accept that parameter.
- `Invoice.upcoming/2` used `GET /v1/invoices/upcoming`, which Stripe removed
  in API version `2025-03-31.basil` (this library's default). It now delegates
  to `Invoice.create_preview/2`.
- `Webhook.verify/3` and `Webhook.construct_event/3` return
  `{:error, "missing webhook secret"}` instead of raising when no secret is
  configured, reject non-string payloads, and require the JSON payload to be
  an object.
- Auto-pagination no longer crashes when Stripe returns `has_more: true` with
  an empty page, and emits an error for an unexpected response shape.
- `list_all/2` with `ending_before` returned the wrong items after the first
  page: it turned around and paged forward past the cursor.
- Auto-pagination emits an error instead of requesting the same page forever
  when the last item of a page has no `id`.
- Auto-pagination emits an error and stops when the API repeats a cursor.
  Before, a repeated page or a cycle of pages made the stream endless.
- Errors with HTTP status 401 and 429 have the types `:authentication` and
  `:rate_limit`. Stripe sends both as `invalid_request_error`, so the
  documented types never matched.
- An error response whose `error` field is not an object returns
  `{:error, %StripeManaged.Error{}}` instead of raising.
- `idempotency_key: nil` or `""` gets a generated key. Before, the POST was sent
  without a usable key, and an automatic retry could create a duplicate refund.
- A 409 response is retried. Stripe sends it while an earlier attempt with the
  same idempotency key is still running.
- The IDs `"."` and `".."` raise `ArgumentError`. URL-encoding leaves them
  unchanged, so they pointed the request at a parent path.
- `Subscription.cancel/3` with `cancel_at_period_end: false` no longer sends
  that parameter to the cancel endpoint, which doesn't accept it. The string
  `"false"` cancels immediately too, instead of sending an update.
- `DateTime` parameters are sent as Unix timestamps and other structs, such as
  `Date` or `Decimal`, as strings, instead of raising.

### Added

- `Invoice.create_preview/2`.
- `Client.get_with_params/3`, `Client.delete_with_params/3`, and `Client.path/2`.
- `:idempotency_key` and `:max_retries` request options.

### Deprecated

- `Invoice.upcoming/2`. Use `Invoice.create_preview/2`.

### Documentation

- README and the Phoenix example read `current_period_end` from subscription
  items, and an invoice's subscription from `parent.subscription_details`,
  where they live since API version `2025-03-31.basil`.
- The `CacheBodyReader` example no longer crashes on a body over the size limit.
- New sections on retries and idempotency, and on errors during
  auto-pagination.
- HexDocs now include the changelog, the Phoenix example, and the license.

### Removed

- Unused `mox` test dependency.
