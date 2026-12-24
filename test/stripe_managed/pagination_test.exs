defmodule StripeManaged.PaginationTest do
  use ExUnit.Case, async: true

  alias StripeManaged.{Client, TestHelpers}

  # Mock server routes that count requests report each one to the pid in the API key.
  setup do
    pid = self() |> :erlang.pid_to_list() |> to_string()
    %{opts: Keyword.put(TestHelpers.test_opts(), :api_key, pid)}
  end

  # Queries of the requests the server received from this test, in order.
  defp received_requests do
    receive do
      {:request, query} -> [URI.decode_query(query) | received_requests()]
    after
      0 -> []
    end
  end

  test "list_paginated/3 fetches multiple pages", %{opts: opts} do
    items = Client.list_paginated("/v1/paginated", %{}, opts) |> Enum.to_list()
    assert length(items) == 4
    assert Enum.map(items, & &1["id"]) == ["item_1", "item_2", "item_3", "item_4"]
  end

  test "list_paginated/3 with default params", %{opts: opts} do
    items = Client.list_paginated("/v1/products", %{}, opts) |> Enum.to_list()
    assert length(items) == 2
  end

  describe "list_paginated/3 page size" do
    test "fetches 100 items per request by default", %{opts: opts} do
      items = Client.list_paginated("/v1/numbered", %{}, opts) |> Enum.to_list()

      assert Enum.map(items, & &1["id"]) == Enum.map(1..1000, &"item_#{&1}")

      requests = received_requests()
      assert length(requests) == 10
      assert Enum.all?(requests, &(&1["limit"] == "100"))
    end

    test "keeps the caller's limit", %{opts: opts} do
      for params <- [%{limit: 7}, %{"limit" => 7}] do
        items = Client.list_paginated("/v1/numbered", params, opts) |> Enum.take(14)
        assert Enum.map(items, & &1["id"]) == Enum.map(1..14, &"item_#{&1}")

        assert received_requests() == [
                 %{"limit" => "7"},
                 %{"limit" => "7", "starting_after" => "item_7"}
               ]
      end
    end
  end

  describe "list_paginated/3 edge cases" do
    test "stops when has_more is true but data is empty", %{opts: opts} do
      assert Client.list_paginated("/v1/paginated_empty_has_more", %{}, opts) |> Enum.to_list() ==
               []
    end

    test "emits error and halts when a later page fails", %{opts: opts} do
      opts = Keyword.put(opts, :max_retries, 0)
      items = Client.list_paginated("/v1/paginated_error", %{}, opts) |> Enum.to_list()

      assert [%{"id" => "item_1"}, {:error, %StripeManaged.Error{status: 500}}] = items
    end

    test "emits error for an unexpected response shape", %{opts: opts} do
      assert [{:error, %StripeManaged.Error{type: :api_error}}] =
               Client.list_paginated("/v1/paginated_not_a_list", %{}, opts) |> Enum.to_list()
    end

    test "emits error for a failed first page", %{opts: opts} do
      assert [{:error, %StripeManaged.Error{status: 404}}] =
               Client.list_paginated("/v1/error/404", %{}, opts) |> Enum.to_list()
    end

    test "is lazy and fetches only needed pages", %{opts: opts} do
      assert Client.list_paginated("/v1/paginated", %{}, opts) |> Enum.take(1) == [
               %{"id" => "item_1"}
             ]
    end

    test "starts after a user-supplied starting_after", %{opts: opts} do
      for params <- [%{starting_after: "item_850"}, %{"starting_after" => "item_850"}] do
        items = Client.list_paginated("/v1/numbered", params, opts) |> Enum.map(& &1["id"])
        assert items == Enum.map(851..1000, &"item_#{&1}")
        assert length(received_requests()) == 2
      end
    end

    test "ending_before pages backward and returns only items before the cursor", %{opts: opts} do
      for params <- [%{ending_before: "item_251"}, %{"ending_before" => "item_251"}] do
        items = Client.list_paginated("/v1/numbered", params, opts) |> Enum.take(1000)
        assert Enum.map(items, & &1["id"]) == Enum.map(250..1//-1, &"item_#{&1}")
        assert length(received_requests()) == 3
      end
    end

    test "emits an error instead of looping when the last item has no id", %{opts: opts} do
      items = Client.list_paginated("/v1/paginated_no_id", %{}, opts) |> Enum.take(5)
      assert [%{"amount" => 1}, {:error, %StripeManaged.Error{type: :api_error}}] = items
    end
  end

  # Enum.take/2 keeps a regression from hanging the test.
  describe "list_paginated/3 with a repeated cursor" do
    test "stops when the same page is returned forever", %{opts: opts} do
      items = Client.list_paginated("/v1/paginated_same_page", %{}, opts) |> Enum.take(20)

      assert ["item_1", "item_2", "item_1", "item_2", {:error, error}] = ids(items)
      assert %StripeManaged.Error{type: :api_error, message: message} = error
      assert message =~ "repeated"
      assert message =~ "item_2"

      assert received_requests() == [
               %{"limit" => "100"},
               %{"limit" => "100", "starting_after" => "item_2"}
             ]
    end

    test "stops when pages form a cycle A, B, A", %{opts: opts} do
      items = Client.list_paginated("/v1/paginated_cycle", %{}, opts) |> Enum.take(20)

      assert ["item_a", "item_b", "item_a", {:error, %StripeManaged.Error{type: :api_error}}] =
               ids(items)

      assert Enum.map(received_requests(), & &1["starting_after"]) == [nil, "item_a", "item_b"]
    end

    test "stops when the caller's starting_after is repeated", %{opts: opts} do
      for params <- [%{starting_after: "item_2"}, %{"starting_after" => "item_2"}] do
        items = Client.list_paginated("/v1/paginated_same_page", params, opts) |> Enum.take(20)

        assert ["item_1", "item_2", {:error, %StripeManaged.Error{type: :api_error}}] = ids(items)
        assert received_requests() == [%{"limit" => "100", "starting_after" => "item_2"}]
      end
    end

    test "stops when the caller's ending_before is repeated", %{opts: opts} do
      params = %{ending_before: "item_1"}
      items = Client.list_paginated("/v1/paginated_same_page", params, opts) |> Enum.take(20)

      assert ["item_2", "item_1", {:error, %StripeManaged.Error{type: :api_error}}] = ids(items)
      assert received_requests() == [%{"limit" => "100", "ending_before" => "item_1"}]
    end

    test "stops when a later ending_before page is repeated", %{opts: opts} do
      params = %{ending_before: "item_9"}
      items = Client.list_paginated("/v1/paginated_same_page", params, opts) |> Enum.take(20)

      assert [
               "item_2",
               "item_1",
               "item_2",
               "item_1",
               {:error, %StripeManaged.Error{type: :api_error}}
             ] = ids(items)

      assert Enum.map(received_requests(), & &1["ending_before"]) == ["item_9", "item_1"]
    end
  end

  defp ids(items) do
    Enum.map(items, fn
      %{"id" => id} -> id
      error -> error
    end)
  end
end
