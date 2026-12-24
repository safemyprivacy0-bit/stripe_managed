defmodule StripeManaged.MockServer do
  @moduledoc """
  A Plug-based mock server for testing Stripe API calls.

  Starts a Bandit/Cowboy server on a random port and intercepts
  requests to return fixture data.
  """

  use Plug.Router

  plug(:match)
  plug(Plug.Parsers, parsers: [:urlencoded, :json], json_decoder: Jason)
  plug(:dispatch)

  # -- Products --

  post "/v1/products/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "product",
      "name" => conn.body_params["name"] || "Test Product",
      "active" => true,
      "created" => 1_700_000_000
    })
  end

  post "/v1/products" do
    json(conn, 200, %{
      "id" => "prod_test123",
      "object" => "product",
      "name" => conn.body_params["name"] || "Test Product",
      "description" => conn.body_params["description"],
      "tax_code" => conn.body_params["tax_code"],
      "default_price" => "price_test123",
      "active" => true,
      "created" => 1_700_000_000
    })
  end

  get "/v1/products/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "product",
      "name" => "Test Product",
      "active" => true,
      "created" => 1_700_000_000
    })
  end

  delete "/v1/products/:id" do
    json(conn, 200, %{"id" => id, "object" => "product", "deleted" => true})
  end

  get "/v1/products" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [
        %{"id" => "prod_1", "object" => "product", "name" => "Product 1"},
        %{"id" => "prod_2", "object" => "product", "name" => "Product 2"}
      ],
      "has_more" => false
    })
  end

  # -- Prices --

  post "/v1/prices/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "price",
      "unit_amount" => 2900,
      "currency" => "usd",
      "active" => conn.body_params["active"] != "false"
    })
  end

  post "/v1/prices" do
    json(conn, 200, %{
      "id" => "price_test123",
      "object" => "price",
      "product" => conn.body_params["product"] || "prod_test123",
      "unit_amount" => conn.body_params["unit_amount"] || "2900",
      "currency" => conn.body_params["currency"] || "usd",
      "active" => true
    })
  end

  get "/v1/prices/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "price",
      "unit_amount" => 2900,
      "currency" => "usd"
    })
  end

  get "/v1/prices" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [%{"id" => "price_1", "object" => "price", "unit_amount" => 2900}],
      "has_more" => false
    })
  end

  # -- Checkout Sessions --

  post "/v1/checkout/sessions" do
    json(conn, 200, %{
      "id" => "cs_test123",
      "object" => "checkout.session",
      "url" => "https://checkout.stripe.com/c/pay/cs_test123",
      "mode" => conn.body_params["mode"] || "subscription",
      "status" => "open",
      "payment_status" => "unpaid"
    })
  end

  get "/v1/checkout/sessions/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "checkout.session",
      "status" => "complete",
      "payment_status" => "paid"
    })
  end

  get "/v1/checkout/sessions" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [%{"id" => "cs_1", "object" => "checkout.session", "status" => "complete"}],
      "has_more" => false
    })
  end

  post "/v1/checkout/sessions/:id/expire" do
    json(conn, 200, %{
      "id" => id,
      "object" => "checkout.session",
      "status" => "expired"
    })
  end

  get "/v1/checkout/sessions/:_id/line_items" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [%{"id" => "li_1", "price" => %{"id" => "price_1"}, "quantity" => 1}],
      "has_more" => false
    })
  end

  # -- Subscriptions --

  get "/v1/subscriptions/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "subscription",
      "status" => "active",
      "current_period_end" => 1_710_000_000
    })
  end

  post "/v1/subscriptions/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "subscription",
      "status" => "active",
      "cancel_at_period_end" => conn.body_params["cancel_at_period_end"] == "true"
    })
  end

  delete "/v1/subscriptions/:_id" do
    json(conn, 200, %{
      "id" => "sub_test123",
      "object" => "subscription",
      "status" => "canceled"
    })
  end

  post "/v1/subscriptions/:id/resume" do
    json(conn, 200, %{
      "id" => id,
      "object" => "subscription",
      "status" => "active"
    })
  end

  get "/v1/subscriptions" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [%{"id" => "sub_1", "object" => "subscription", "status" => "active"}],
      "has_more" => false
    })
  end

  # -- Invoices --

  post "/v1/invoices/create_preview" do
    json(conn, 200, %{
      "object" => "invoice",
      "amount_due" => 2900,
      "currency" => "usd",
      "status" => "draft",
      "subscription" => conn.body_params["subscription"]
    })
  end

  get "/v1/invoices/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "invoice",
      "hosted_invoice_url" => "https://invoice.stripe.com/i/inv_test",
      "status" => "paid"
    })
  end

  get "/v1/invoices" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [%{"id" => "in_1", "object" => "invoice", "status" => "paid"}],
      "has_more" => false
    })
  end

  # -- Refunds --

  post "/v1/refunds/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "refund",
      "amount" => 2900,
      "status" => "succeeded"
    })
  end

  post "/v1/refunds" do
    json(conn, 200, %{
      "id" => "re_test123",
      "object" => "refund",
      "amount" => conn.body_params["amount"] || "2900",
      "status" => "succeeded",
      "payment_intent" => conn.body_params["payment_intent"]
    })
  end

  get "/v1/refunds/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "refund",
      "amount" => 2900,
      "status" => "succeeded"
    })
  end

  get "/v1/refunds" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [%{"id" => "re_1", "object" => "refund", "status" => "succeeded"}],
      "has_more" => false
    })
  end

  # -- Customers --

  get "/v1/customers/:id" do
    json(conn, 200, %{
      "id" => id,
      "object" => "customer",
      "email" => "test@example.com"
    })
  end

  get "/v1/customers" do
    json(conn, 200, %{
      "object" => "list",
      "data" => [%{"id" => "cus_1", "object" => "customer", "email" => "test@example.com"}],
      "has_more" => false
    })
  end

  # -- Billing Portal --

  post "/v1/billing_portal/sessions" do
    json(conn, 200, %{
      "id" => "bps_test123",
      "object" => "billing_portal.session",
      "customer" => conn.body_params["customer"],
      "return_url" => conn.body_params["return_url"],
      "url" => "https://billing.stripe.com/p/session/test_123"
    })
  end

  # -- Echo (returns what the server received) --

  match "/v1/echo/*_rest" do
    json(conn, 200, %{
      "method" => conn.method,
      "request_path" => conn.request_path,
      "query_string" => conn.query_string,
      "body_params" => conn.body_params,
      "headers" => Map.new(conn.req_headers)
    })
  end

  # -- Pagination edge cases --

  get "/v1/paginated_empty_has_more" do
    json(conn, 200, %{"object" => "list", "data" => [], "has_more" => true})
  end

  get "/v1/paginated_error" do
    if conn.query_params["starting_after"] do
      json(conn, 500, %{"error" => %{"type" => "api_error", "message" => "boom"}})
    else
      json(conn, 200, %{"object" => "list", "data" => [%{"id" => "item_1"}], "has_more" => true})
    end
  end

  get "/v1/paginated_not_a_list" do
    json(conn, 200, %{"object" => "product", "id" => "prod_1"})
  end

  # A list of 1000 items that follows Stripe's cursor rules.
  get "/v1/numbered" do
    report_request(conn)

    limit = String.to_integer(conn.query_params["limit"] || "10")

    {first, last, has_more} =
      case conn.query_params do
        %{"ending_before" => "item_" <> n} ->
          last = String.to_integer(n) - 1
          first = max(last - limit + 1, 1)
          {first, last, first > 1}

        params ->
          "item_" <> n = params["starting_after"] || "item_0"
          first = String.to_integer(n) + 1
          last = min(first + limit - 1, 1000)
          {first, last, last < 1000}
      end

    data = for n <- first..last//1, do: %{"id" => "item_#{n}"}
    json(conn, 200, %{"object" => "list", "data" => data, "has_more" => has_more})
  end

  get "/v1/paginated_no_id" do
    json(conn, 200, %{"object" => "list", "data" => [%{"amount" => 1}], "has_more" => true})
  end

  # Ignores the cursor and returns the same page forever.
  get "/v1/paginated_same_page" do
    report_request(conn)
    data = [%{"id" => "item_1"}, %{"id" => "item_2"}]
    json(conn, 200, %{"object" => "list", "data" => data, "has_more" => true})
  end

  # Page A leads to page B, and page B leads back to page A.
  get "/v1/paginated_cycle" do
    report_request(conn)
    id = if conn.query_params["starting_after"] == "item_a", do: "item_b", else: "item_a"
    json(conn, 200, %{"object" => "list", "data" => [%{"id" => id}], "has_more" => true})
  end

  # -- Pagination test --

  get "/v1/paginated" do
    starting_after = conn.query_params["starting_after"]

    if starting_after == "item_2" do
      json(conn, 200, %{
        "object" => "list",
        "data" => [%{"id" => "item_3"}, %{"id" => "item_4"}],
        "has_more" => false
      })
    else
      json(conn, 200, %{
        "object" => "list",
        "data" => [%{"id" => "item_1"}, %{"id" => "item_2"}],
        "has_more" => true
      })
    end
  end

  # -- Error routes --

  match "/v1/error/404" do
    json(conn, 404, %{
      "error" => %{
        "type" => "invalid_request_error",
        "code" => "resource_missing",
        "message" => "No such product: 'prod_missing'"
      }
    })
  end

  match "/v1/error/401" do
    json(conn, 401, %{
      "error" => %{
        "type" => "invalid_request_error",
        "message" => "Invalid API Key provided"
      }
    })
  end

  match "/v1/error/503" do
    conn
    |> put_resp_header("retry-after", "0")
    |> json(503, %{"error" => %{"type" => "api_error", "message" => "Service unavailable"}})
  end

  match _ do
    json(conn, 404, %{"error" => %{"type" => "invalid_request_error", "message" => "Not found"}})
  end

  # The API key is the pid of the test, which gets a message for every request
  # the server receives.
  defp report_request(conn) do
    ["Bearer " <> pid] = get_req_header(conn, "authorization")
    send(:erlang.list_to_pid(to_charlist(pid)), {:request, conn.query_string})
  end

  defp json(conn, status, body) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
  end
end
