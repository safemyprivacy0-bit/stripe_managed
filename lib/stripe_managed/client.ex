defmodule StripeManaged.Client do
  @moduledoc """
  HTTP client for the Stripe API.

  Handles authentication, request encoding, response parsing, and retries.
  All resource modules delegate to this module for actual HTTP calls.

  ## Request options

  Every function accepts a keyword list of options. Besides the config keys
  described in `StripeManaged.Config`, the following are supported:

    * `:idempotency_key` - `Idempotency-Key` header for POST requests.
      When omitted, `nil`, or empty, a random key is generated per call so that
      automatic retries of a POST can never create duplicate objects.
    * `:max_retries` - retries for transient failures (default: `2`).
  """

  alias StripeManaged.{Config, Error}

  @type response :: {:ok, map()} | {:error, Error.t()}

  @max_page_size 100

  @doc """
  Performs a GET request.
  """
  @spec get(String.t(), keyword()) :: response()
  def get(path, opts \\ []) do
    request(:get, path, nil, opts)
  end

  @doc """
  Performs a GET request with `params` encoded as the query string.
  """
  @spec get_with_params(String.t(), map(), keyword()) :: response()
  def get_with_params(path, params, opts \\ []) do
    request(:get, path, params, opts)
  end

  @doc """
  Performs a POST request with form-encoded body.
  """
  @spec post(String.t(), map() | nil, keyword()) :: response()
  def post(path, params \\ nil, opts \\ []) do
    request(:post, path, params, opts)
  end

  @doc """
  Performs a DELETE request.
  """
  @spec delete(String.t(), keyword()) :: response()
  def delete(path, opts \\ []) do
    request(:delete, path, nil, opts)
  end

  @doc """
  Performs a DELETE request with `params` encoded as the query string.
  """
  @spec delete_with_params(String.t(), map(), keyword()) :: response()
  def delete_with_params(path, params, opts \\ []) do
    request(:delete, path, params, opts)
  end

  @doc """
  Lists resources with auto-pagination support.

  Returns a Stream that lazily fetches pages of 100 items, Stripe's maximum.
  Pass `limit` to change the page size. If a page request fails, the stream
  emits a single `{:error, %StripeManaged.Error{}}` element and halts.
  If the API repeats a cursor, the stream emits that page's items, then one such
  error, and halts instead of fetching the same pages forever.

  With `ending_before`, the stream pages backward from that object and emits
  items in chronological order, like Stripe's own libraries.
  """
  @spec list_paginated(String.t(), map(), keyword()) :: Enumerable.t()
  def list_paginated(path, params \\ %{}, opts \\ []) do
    params = Map.new(params, fn {key, value} -> {to_string(key), value} end)
    backward? = params["ending_before"] != nil and params["starting_after"] == nil
    cursor = if backward?, do: "ending_before", else: "starting_after"

    Stream.resource(
      fn -> {Map.put_new(params, "limit", @max_page_size), MapSet.new([params[cursor]])} end,
      fn
        nil ->
          {:halt, nil}

        {params, used_cursors} ->
          case get_with_params(path, params, opts) do
            {:ok, %{"data" => data} = body} when is_list(data) ->
              data = if backward?, do: Enum.reverse(data), else: data
              {errors, next} = next_page(List.last(data), body, params, cursor, used_cursors)
              {data ++ errors, next}

            {:ok, body} ->
              {[{:error, Error.from_response(body, 200)}], nil}

            {:error, _} = error ->
              {[error], nil}
          end
      end,
      fn _ -> :ok end
    )
  end

  @doc """
  Builds a resource path, URL-encoding each dynamic segment.

      iex> StripeManaged.Client.path("/v1/customers", ["cus_123"])
      "/v1/customers/cus_123"

      iex> StripeManaged.Client.path("/v1/customers", ["../charges"])
      "/v1/customers/..%2Fcharges"

  Raises `ArgumentError` for a `nil` or empty segment, which would otherwise
  silently turn a retrieve into a list request, and for `"."` and `".."`,
  which servers resolve to a parent path even when encoded.
  """
  @spec path(String.t(), [String.t()]) :: String.t()
  def path(base, segments) do
    Enum.reduce(segments, base, fn segment, acc ->
      acc <> "/" <> encode_segment(segment)
    end)
  end

  defp encode_segment(segment) when segment in [nil, ""] do
    raise ArgumentError, "expected a non-empty ID, got: #{inspect(segment)}"
  end

  defp encode_segment(segment) when segment in [".", ".."] do
    raise ArgumentError, "expected an ID, got a relative path segment: #{inspect(segment)}"
  end

  defp encode_segment(segment) do
    URI.encode(to_string(segment), &URI.char_unreserved?/1)
  end

  # -- Private --

  defp request(method, path, params, opts) do
    req =
      Req.new(
        method: method,
        url: Config.base_url(opts) <> path,
        headers: headers(method, opts),
        # No :retry_delay: Req 0.7 ignores a 429/503 Retry-After header when it is set.
        retry: &retry?/2,
        max_retries: Keyword.get(opts, :max_retries, 2)
      )
      |> put_params(method, params)

    case Req.request(req) do
      {:ok, %Req.Response{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, Error.from_response(body, status)}

      {:error, reason} ->
        {:error, Error.network_error(reason)}
    end
  end

  defp next_page(%{"id" => id}, %{"has_more" => true}, params, cursor, used_cursors)
       when is_binary(id) do
    if MapSet.member?(used_cursors, id) do
      message = "Pagination stopped: the API repeated the #{cursor} cursor #{inspect(id)}"
      {[{:error, %Error{type: :api_error, message: message, status: 200}}], nil}
    else
      {[], {Map.put(params, cursor, id), MapSet.put(used_cursors, id)}}
    end
  end

  # Without an ID there is no cursor, and repeating the same request would loop forever.
  defp next_page(%{}, %{"has_more" => true} = body, _params, _cursor, _used_cursors),
    do: {[{:error, Error.from_response(body, 200)}], nil}

  defp next_page(_last, _body, _params, _cursor, _used_cursors), do: {[], nil}

  # Req's :transient rules plus 409, which Stripe sends while an earlier attempt
  # with the same idempotency key is still running.
  defp retry?(_request, %Req.Response{status: status}),
    do: status in [408, 409, 429, 500, 502, 503, 504]

  defp retry?(_request, %Req.TransportError{reason: reason}),
    do: reason in [:timeout, :econnrefused, :closed]

  defp retry?(_request, %Req.HTTPError{protocol: :http2, reason: reason}),
    do: reason in [:unprocessed, :pool_not_available]

  defp retry?(_request, _exception), do: false

  defp put_params(req, _method, nil), do: req
  defp put_params(req, :post, params), do: Req.merge(req, form: flatten_params(params))
  defp put_params(req, _method, params), do: Req.merge(req, params: flatten_params(params))

  defp headers(method, opts) do
    [
      {"authorization", "Bearer #{Config.api_key(opts)}"},
      {"stripe-version", Config.api_version(opts)}
    ] ++ idempotency_header(method, opts)
  end

  # The key is fixed before Req runs, so every retry of the same POST
  # carries the same key and Stripe deduplicates it.
  defp idempotency_header(:post, opts) do
    key = Keyword.get(opts, :idempotency_key)
    key = if key in [nil, ""], do: generate_idempotency_key(), else: key
    [{"idempotency-key", key}]
  end

  defp idempotency_header(_method, _opts), do: []

  defp generate_idempotency_key do
    :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
  end

  @doc false
  def flatten_params(params) when is_map(params) do
    params
    |> Enum.flat_map(fn {k, v} -> flatten_key(to_string(k), v) end)
  end

  def flatten_params(params) when is_list(params), do: params

  # nil values are omitted; pass "" to unset a field in Stripe.
  defp flatten_key(_key, nil), do: []

  # Stripe takes every timestamp as Unix seconds.
  defp flatten_key(key, %DateTime{} = value), do: [{key, DateTime.to_unix(value)}]

  defp flatten_key(key, value) when is_struct(value), do: [{key, to_string(value)}]

  defp flatten_key(key, value) when is_map(value) do
    Enum.flat_map(value, fn {k, v} ->
      flatten_key("#{key}[#{k}]", v)
    end)
  end

  defp flatten_key(key, values) when is_list(values) do
    values
    |> Enum.with_index()
    |> Enum.flat_map(fn {v, i} -> flatten_key("#{key}[#{i}]", v) end)
  end

  defp flatten_key(key, value) when is_atom(value) do
    [{key, to_string(value)}]
  end

  defp flatten_key(key, value) do
    [{key, value}]
  end
end
