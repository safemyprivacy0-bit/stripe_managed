defmodule StripeManaged.RetryTest do
  use ExUnit.Case, async: true

  alias StripeManaged.{Client, TestHelpers}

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
  test "retries a 409, sent while an earlier attempt with the same key still runs", %{opts: opts} do
    task = Task.async(fn -> Client.post("/v1/error/409", %{}, opts) end)

    # The first backoff takes about 1 s, so a call without a result is waiting to retry.
    assert Task.yield(task, 20) == nil
    Task.shutdown(task, :brutal_kill)
  end
end
