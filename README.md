# StripeManaged

[![CI](https://github.com/safemyprivacy0-bit/stripe_managed/actions/workflows/ci.yml/badge.svg)](https://github.com/safemyprivacy0-bit/stripe_managed/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/badge/coverage-95%25-brightgreen)](https://github.com/safemyprivacy0-bit/stripe_managed)
[![GitHub Release](https://img.shields.io/github/v/release/safemyprivacy0-bit/stripe_managed)](https://github.com/safemyprivacy0-bit/stripe_managed/releases)
[![Hex.pm](https://img.shields.io/hexpm/v/stripe_managed?color=purple)](https://hex.pm/packages/stripe_managed)
[![Hex Docs](https://img.shields.io/badge/hex-docs-blue)](https://hexdocs.pm/stripe_managed)
[![Elixir](https://img.shields.io/badge/elixir-1.17%2B-blueviolet)](https://elixir-lang.org/)
[![OTP](https://img.shields.io/badge/OTP-27%2B-blue)](https://www.erlang.org/)
[![License](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

Elixir client for [Stripe Managed Payments](https://docs.stripe.com/payments/managed-payments) - sell digital products with Stripe as your merchant of record.

Stripe handles tax compliance (80+ countries), fraud prevention, dispute management, and customer support. You handle products and checkout.

> **New here?** See [examples/selling_saas.md](examples/selling_saas.md) for a complete Phoenix integration guide - from setup to checkout to webhook handling.

## What is Stripe Managed Payments?

Stripe acts as the **merchant of record** for your digital product sales. This means:

- Stripe calculates, collects, and remits taxes in 80+ countries
- Stripe handles fraud prevention and dispute responses automatically
- Customers see "Sold through Link" at checkout
- Customers manage orders, payment methods, and refunds via the Link app
- You keep control of products, pricing, and subscription management

**Supported products**: SaaS, software downloads, video games, digital media, e-books, online courses, and eligible website or information services. Physical goods and professional services are not supported.

**Supported integration**: This library exposes Stripe-hosted Checkout Sessions. Managed Payments also supports Payment Links, but this library doesn't currently provide a dedicated Payment Links module. Managed Payments doesn't support Connect platforms.

## Installation

Add to your `mix.exs`:

```elixir
def deps do
  [
    {:stripe_managed, "~> 0.2"}
  ]
end
```

## Configuration

Only `api_key` is required. Everything else has sensible defaults.

```elixir
# config/runtime.exs
config :stripe_managed,
  api_key: System.get_env("STRIPE_SECRET_KEY"),
  webhook_secret: System.get_env("STRIPE_WEBHOOK_SECRET")
```

| Option | Default | Description |
|--------|---------|-------------|
| `api_key` | *required* | Stripe secret key (`sk_live_...` or `sk_test_...`) |
| `webhook_secret` | `nil` | Webhook signing secret (`whsec_...`), required for webhook verification |
| `api_version` | `"2025-03-31.basil"` | Stripe API version, only change if Stripe releases a newer one |
| `base_url` | `"https://api.stripe.com"` | API base URL, override for testing |

## Prerequisites

Before using this library:

1. Create a [Stripe account](https://dashboard.stripe.com/register)
2. Activate Managed Payments in your [Dashboard settings](https://dashboard.stripe.com/settings/managed-payments)
3. Accept the Managed Payments terms of service
4. Get your API keys from [Dashboard > Developers > API keys](https://dashboard.stripe.com/apikeys)

## Complete workflow

This is the typical flow for selling a digital product with Managed Payments:

### 1. Create a product with a price

Every product needs a [tax code](https://docs.stripe.com/tax/tax-codes) eligible for Managed Payments. Use `StripeManaged.TaxCode` to find the right one.

```elixir
# SaaS product for business customers with monthly billing
{:ok, product} = StripeManaged.Product.create(%{
  name: "Pro Plan",
  description: "Full access to all features",
  tax_code: StripeManaged.TaxCode.saas_business(),
  default_price_data: %{
    unit_amount: 2900,
    currency: "usd",
    recurring: %{interval: "month"}
  }
})

product["id"]             # => "prod_abc123"
product["default_price"]  # => "price_xyz789"
```

You can also add extra prices to an existing product:

```elixir
# Add yearly price with discount
{:ok, yearly} = StripeManaged.Price.create(%{
  product: product["id"],
  unit_amount: 29000,
  currency: "usd",
  recurring: %{interval: "year"}
})
```

### 2. Create a checkout session

This library creates Managed Payments sales through Stripe Checkout. Set `managed_payments: %{enabled: true}` to activate merchant of record mode for the session.

```elixir
# Subscription checkout
{:ok, session} = StripeManaged.CheckoutSession.create(%{
  line_items: [%{price: product["default_price"], quantity: 1}],
  mode: "subscription",
  managed_payments: %{enabled: true},
  success_url: "https://yourapp.com/success?session_id={CHECKOUT_SESSION_ID}",
  cancel_url: "https://yourapp.com/pricing"
})

# Redirect customer to Stripe Checkout
redirect(external: session["url"])
```

For one-time purchases (e.g. e-book, software download):

```elixir
{:ok, session} = StripeManaged.CheckoutSession.create(%{
  line_items: [%{price: "price_ebook", quantity: 1}],
  mode: "payment",
  managed_payments: %{enabled: true},
  success_url: "https://yourapp.com/download"
})
```

> **Stored payment methods:** A payment method collected for a Managed Payments transaction is authorized for Managed Payments only. Obtain separate customer authorization before charging it in any non-Managed-Payments transaction.

### 3. Handle the webhook

After payment, Stripe sends a `checkout.session.completed` event. Use it to provision access.

```elixir
# router.ex
post "/webhooks/stripe", StripeWebhookController, :handle

# stripe_webhook_controller.ex
defmodule MyAppWeb.StripeWebhookController do
  use MyAppWeb, :controller

  def handle(conn, _params) do
    payload = conn.assigns.raw_body
    signature = Plug.Conn.get_req_header(conn, "stripe-signature") |> List.first()

    case StripeManaged.Webhook.construct_event(payload, signature) do
      {:ok, %{"type" => "checkout.session.completed"} = event} ->
        session = event["data"]["object"]
        customer_id = session["customer"]
        subscription_id = session["subscription"]
        # Provision access for the customer
        MyApp.Billing.activate_subscription(customer_id, subscription_id)
        send_resp(conn, 200, "ok")

      {:ok, %{"type" => "customer.subscription.deleted"} = event} ->
        sub = event["data"]["object"]
        MyApp.Billing.deactivate_subscription(sub["id"])
        send_resp(conn, 200, "ok")

      {:ok, %{"type" => "invoice.payment_failed"} = event} ->
        invoice = event["data"]["object"]
        # Since API version 2025-03-31.basil, the subscription lives under "parent"
        subscription_id = invoice["parent"]["subscription_details"]["subscription"]
        MyApp.Billing.handle_payment_failure(subscription_id)
        send_resp(conn, 200, "ok")

      {:ok, _event} ->
        # Acknowledge events we don't handle
        send_resp(conn, 200, "ok")

      {:error, reason} ->
        send_resp(conn, 400, reason)
    end
  end
end
```

To receive the raw body for signature verification, add a body reader plug in your endpoint:

```elixir
# endpoint.ex
plug Plug.Parsers,
  parsers: [:urlencoded, :multipart, :json],
  pass: ["*/*"],
  body_reader: {MyAppWeb.CacheBodyReader, :read_body, []},
  json_decoder: Jason
```

```elixir
# lib/my_app_web/cache_body_reader.ex
defmodule MyAppWeb.CacheBodyReader do
  def read_body(conn, opts) do
    # A body over the size limit returns {:more, ...}, which Plug.Parsers turns into a 413
    with {:ok, body, conn} <- Plug.Conn.read_body(conn, opts) do
      {:ok, body, Plug.Conn.assign(conn, :raw_body, body)}
    end
  end
end
```

### 4. Manage subscriptions

```elixir
# Get subscription details
{:ok, sub} = StripeManaged.Subscription.retrieve("sub_abc123")
sub["status"]              # => "active"
# Since API version 2025-03-31.basil, billing periods live on subscription items
[item | _] = sub["items"]["data"]
item["current_period_end"]  # => 1710000000 (Unix timestamp)

# Cancel at end of billing period (customer keeps access until then).
# Sent as a subscription update, since Stripe's cancel endpoint doesn't accept it.
{:ok, sub} = StripeManaged.Subscription.cancel("sub_abc123", %{
  cancel_at_period_end: true
})

# Undo a scheduled cancellation
{:ok, sub} = StripeManaged.Subscription.update("sub_abc123", %{cancel_at_period_end: false})

# Cancel immediately
{:ok, canceled} = StripeManaged.Subscription.cancel("sub_abc123")

# Upgrade/downgrade - change price
{:ok, updated} = StripeManaged.Subscription.update("sub_abc123", %{
  items: [%{id: "si_item123", price: "price_yearly"}],
  payment_behavior: "default_incomplete"
})

# Resume a paused subscription
{:ok, resumed} = StripeManaged.Subscription.resume("sub_abc123")

# List all active subscriptions
{:ok, result} = StripeManaged.Subscription.list(%{status: "active", limit: 100})
result["data"]  # => [%{"id" => "sub_...", "status" => "active"}, ...]
```

### 5. Issue refunds

```elixir
# Full refund
{:ok, refund} = StripeManaged.Refund.create(%{
  payment_intent: "pi_abc123"
})

# Partial refund (amount in cents)
{:ok, refund} = StripeManaged.Refund.create(%{
  payment_intent: "pi_abc123",
  amount: 1500,
  reason: "requested_by_customer"
})

# Note: customers can also request refunds via Link support.
# Stripe may issue refunds at their discretion within 60 days.
```

### 6. Work with invoices

```elixir
# Get invoice with hosted URL (send to customer)
{:ok, invoice} = StripeManaged.Invoice.retrieve("in_abc123")
invoice["hosted_invoice_url"]  # => "https://invoice.stripe.com/i/..."
invoice["status"]              # => "paid"

# Preview next invoice amount before it's generated
{:ok, preview} = StripeManaged.Invoice.create_preview(%{subscription: "sub_abc123"})
preview["amount_due"]   # => 2900
preview["currency"]     # => "usd"

# List all invoices for a subscription
{:ok, result} = StripeManaged.Invoice.list(%{subscription: "sub_abc123"})
```

## Products and prices

```elixir
# Create product without inline price
{:ok, product} = StripeManaged.Product.create(%{
  name: "Starter Plan",
  tax_code: StripeManaged.TaxCode.saas_business()
})

# Update product
{:ok, updated} = StripeManaged.Product.update(product["id"], %{
  name: "Starter Plan (Legacy)",
  active: false
})

# Retrieve product
{:ok, product} = StripeManaged.Product.retrieve("prod_abc123")

# Delete product (only if it has no prices)
{:ok, deleted} = StripeManaged.Product.delete("prod_abc123")

# List prices for a product
{:ok, result} = StripeManaged.Price.list(%{product: "prod_abc123"})

# Deactivate a price (cannot delete prices)
{:ok, _} = StripeManaged.Price.update("price_abc123", %{active: false})
```

## Customers

Customers are created automatically by Checkout Sessions. You can retrieve and list them:

```elixir
{:ok, customer} = StripeManaged.Customer.retrieve("cus_abc123")
customer["email"]  # => "user@example.com"

{:ok, result} = StripeManaged.Customer.list(%{email: "user@example.com"})
```

## Tax codes

Only products with eligible tax codes can be sold through Managed Payments. `StripeManaged.TaxCode` contains a 76-code snapshot of Stripe's official catalog, verified on July 16, 2026.

```elixir
# SaaS for individuals (Notion, Spotify, Netflix)
StripeManaged.TaxCode.saas_personal()           # => "txcd_10103000"

# SaaS for companies (Slack, Jira, HubSpot)
StripeManaged.TaxCode.saas_business()           # => "txcd_10103001"

# Downloadable software for individuals
StripeManaged.TaxCode.software_personal()       # => "txcd_10202000"

# Downloadable software for businesses (IDE, design tools)
StripeManaged.TaxCode.software_business()       # => "txcd_10202003"

# Video games (Steam-style digital distribution)
StripeManaged.TaxCode.video_games_downloaded()  # => "txcd_10201000"

# Downloaded e-books with permanent rights
StripeManaged.TaxCode.digital_books_downloaded() # => "txcd_10302000"

# Streamed online courses
StripeManaged.TaxCode.online_courses_streamed() # => "txcd_20060158"

# Cloud-hosted AI services
StripeManaged.TaxCode.aiaas_cloud_personal()    # => "txcd_10105001"
StripeManaged.TaxCode.aiaas_cloud_business()    # => "txcd_10105002"

# Check if a code is eligible for Managed Payments
StripeManaged.TaxCode.eligible?("txcd_10103000")  # => true
StripeManaged.TaxCode.eligible?("txcd_99999999")  # => false

# Get human-readable description
StripeManaged.TaxCode.description("txcd_10103000")
# => "Software as a service (SaaS) - personal use"

# Get all 76 verified codes as a map
StripeManaged.TaxCode.all()
# => %{"txcd_10103000" => "Software as a service (SaaS) - personal use", ...}
```

> **Personal vs business?** Stripe uses `personal` (B2C) and `business` (B2B) variants.
> The distinction is relevant only in markets where Stripe differentiates the tax treatment, including the US. Check the [current Managed Payments eligibility list](https://docs.stripe.com/payments/managed-payments/eligibility) or Dashboard before creating production Products because Stripe can change eligibility independently of this library.

## Auto-pagination

All `list/2` calls return a single page (default 10 items). Use `list_all/2` to stream through every result:

```elixir
# Stream all active products
StripeManaged.Product.list_all(%{active: true})
|> Stream.filter(fn p -> p["tax_code"] == StripeManaged.TaxCode.saas_business() end)
|> Enum.to_list()

# Count all subscriptions
StripeManaged.Subscription.list_all(%{status: "active"})
|> Enum.count()
```

The stream fetches pages lazily - it only hits the API when you consume more items. Each page holds 100 items, Stripe's maximum, so a long list takes as few requests as possible. Pass `limit` for smaller pages.

With `ending_before`, the stream pages backward from that object and returns items in chronological order, like Stripe's own libraries.

If a page request fails or the API repeats a page cursor, the stream emits a single `{:error, %StripeManaged.Error{}}` element and stops, so check for it when consuming large lists.

## Per-request config

Override global config on any call. Useful for multi-tenant setups or testing:

```elixir
# Use a different API key for this call
{:ok, product} = StripeManaged.Product.retrieve("prod_abc",
  api_key: "sk_test_other_account"
)

# Point at a local mock server
{:ok, product} = StripeManaged.Product.list(%{},
  api_key: "sk_test_fake",
  base_url: "http://localhost:4001"
)
```

## Retries and idempotency

Transient failures (network errors, 409, 429, 5xx) are retried up to 2 times with exponential backoff. Every POST carries an `Idempotency-Key` header, generated per call, so a retried request never creates a duplicate refund or checkout session. Pass your own key to make retries across calls safe too:

```elixir
StripeManaged.Refund.create(%{payment_intent: "pi_abc123"},
  idempotency_key: "refund-order-42",
  max_retries: 3
)
```

Parameters set to `nil` are omitted from requests. Send `""` to unset a field in Stripe. A `DateTime` is sent as a Unix timestamp, and other structs, such as `Date` or `Decimal`, as strings.

## Error handling

All API calls return `{:ok, map()}` or `{:error, %StripeManaged.Error{}}`:

```elixir
case StripeManaged.Product.retrieve("prod_nonexistent") do
  {:ok, product} ->
    IO.puts(product["name"])

  {:error, %StripeManaged.Error{type: :invalid_request, message: msg}} ->
    IO.puts("Not found: #{msg}")

  {:error, %StripeManaged.Error{type: :authentication}} ->
    IO.puts("Bad API key")

  {:error, %StripeManaged.Error{type: :rate_limit}} ->
    IO.puts("Too many requests, slow down")

  {:error, %StripeManaged.Error{type: :network, message: msg}} ->
    IO.puts("Network issue: #{msg}")
end
```

Error types: `:api_error`, `:invalid_request`, `:authentication`, `:rate_limit`, `:card_error`, `:idempotency_error`, `:network`.

## Testing

The library ships with per-request config, so you can point it at a mock server in tests:

```elixir
# test/my_app/billing_test.exs
setup do
  # Start your mock or use the built-in mock server from this library
  %{opts: [api_key: "sk_test_fake", base_url: "http://localhost:#{port}"]}
end

test "creates checkout session", %{opts: opts} do
  {:ok, session} = StripeManaged.CheckoutSession.create(%{
    line_items: [%{price: "price_test", quantity: 1}],
    mode: "subscription",
    managed_payments: %{enabled: true},
    success_url: "http://localhost/success"
  }, opts)

  assert session["url"] =~ "checkout.stripe.com"
end
```

For integration tests against Stripe sandbox:

```elixir
# Run with: STRIPE_TEST_KEY=sk_test_... mix test --only integration
@moduletag :integration

test "full product lifecycle" do
  opts = [api_key: System.get_env("STRIPE_TEST_KEY")]

  {:ok, product} = StripeManaged.Product.create(%{
    name: "Test Product",
    tax_code: StripeManaged.TaxCode.saas_business()
  }, opts)

  assert product["id"] =~ "prod_"
end
```

## Supported resources

| Module | Operations |
|--------|------------|
| `StripeManaged.Product` | create, retrieve, update, delete, list, list_all |
| `StripeManaged.Price` | create, retrieve, update, list, list_all |
| `StripeManaged.CheckoutSession` | create, retrieve, list, expire, list_line_items |
| `StripeManaged.BillingPortal` | create_session |
| `StripeManaged.Subscription` | retrieve, update, cancel, resume, list, list_all |
| `StripeManaged.Invoice` | retrieve, list, list_all, create_preview |
| `StripeManaged.Refund` | create, retrieve, update, list, list_all |
| `StripeManaged.Customer` | retrieve, list, list_all |
| `StripeManaged.Webhook` | construct_event, verify |
| `StripeManaged.TaxCode` | all, eligible?, description + helpers |

## License

MIT
