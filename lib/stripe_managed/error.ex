defmodule StripeManaged.Error do
  @moduledoc """
  Structured error returned by all API calls.

  ## Fields

    * `:type` - error category (`:api_error`, `:card_error`, `:idempotency_error`,
      `:invalid_request`, `:authentication`, `:rate_limit`, `:network`)
    * `:code` - Stripe error code string (e.g. `"resource_missing"`)
    * `:message` - human-readable description
    * `:param` - the parameter that caused the error (if applicable)
    * `:status` - HTTP status code
  """

  @type t :: %__MODULE__{
          type: atom(),
          code: String.t() | nil,
          message: String.t(),
          param: String.t() | nil,
          status: integer() | nil
        }

  defstruct [:type, :code, :message, :param, :status]

  @doc false
  def from_response(%{"error" => %{} = error}, status) do
    %__MODULE__{
      type: parse_type(status, error["type"]),
      code: error["code"],
      message: error["message"] || "Unknown error",
      param: error["param"],
      status: status
    }
  end

  def from_response(_body, status) do
    %__MODULE__{
      type: parse_type(status, nil),
      message: "Unexpected response (HTTP #{status})",
      status: status
    }
  end

  @doc false
  def network_error(reason) do
    %__MODULE__{
      type: :network,
      message: "Network error: #{inspect(reason)}"
    }
  end

  # Stripe reports 401 and 429 as "invalid_request_error"; only the status tells them apart.
  defp parse_type(401, _type), do: :authentication
  defp parse_type(429, _type), do: :rate_limit
  defp parse_type(_status, "card_error"), do: :card_error
  defp parse_type(_status, "idempotency_error"), do: :idempotency_error
  defp parse_type(_status, "invalid_request_error"), do: :invalid_request
  defp parse_type(_status, _type), do: :api_error
end
