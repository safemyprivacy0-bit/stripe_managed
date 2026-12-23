defmodule StripeManaged.RetryTest do
  # Not async: one test changes Req's global default options.
  use ExUnit.Case, async: false

  alias StripeManaged.{Client, TestHelpers}

  defmodule ConflictOnce do
    @moduledoc "Answers 409 to the first request and 200 to the next ones."
    import Plug.Conn

    def init(test_pid), do: {test_pid, :counters.new(1, [])}

    def call(conn, {test_pid, counter}) do
      :counters.add(counter, 1, 1)
      attempt = :counters.get(counter, 1)
      send(test_pid, {:request, attempt, get_req_header(conn, "idempotency-key")})

      {status, body} =
        if attempt == 1,
          do: {409, ~s({"error": {"type": "idempotency_error"}})},
          else: {200, ~s({"id": "re_1"})}

      conn |> put_resp_content_type("application/json") |> send_resp(status, body)
    end
  end

  setup do
    %{opts: TestHelpers.test_opts()}
  end

  test "retries wait as long as the Retry-After header asks", %{opts: opts} do
    opts = Keyword.put(opts, :max_retries, 1)

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:error, %StripeManaged.Error{status: 503}} = Client.get("/v1/error/503", opts)
      end)

    # Without Retry-After: 0 the first retry would wait about 1 s.
    assert log =~ "will retry in 0ms"
  end

  @tag :capture_log
  test "retries a 409 with the same idempotency key until the request succeeds" do
    # The real backoff starts at about 1 s.
    Req.default_options(retry_delay: 1)
    on_exit(fn -> Req.default_options([]) end)

    start_supervised!(
      {Plug.Cowboy,
       scheme: :http, plug: {ConflictOnce, self()}, options: [port: 0, ref: ConflictOnce]}
    )

    opts = [
      api_key: "sk_test_fake",
      base_url: "http://localhost:#{:ranch.get_port(ConflictOnce)}"
    ]

    assert {:ok, %{"id" => "re_1"}} = Client.post("/v1/refunds", %{payment_intent: "pi_1"}, opts)

    assert_receive {:request, 1, [key]}
    assert_receive {:request, 2, [^key]}
    refute_received {:request, _, _}
    assert key =~ ~r/^[0-9a-f]{32}$/
  end
end
