defmodule Bacon8.Auth.Guardian do
  use Guardian, otp_app: :bacon8

  # Tell Guardian how to encode a resource into a token
  @impl true
  def subject_for_token(%Bacon8.Accounts.User{id: id}, _claims) do
    {:ok, to_string(id)}
  end
  def subject_for_token(_, _), do: {:error, :no_resource}

  # The account's session number goes in the token, so ending its sign-ins ends its tokens (Bacon8.Accounts.Sessions).
  @impl true
  def build_claims(claims, %Bacon8.Accounts.User{session_version: version}, _opts), do: {:ok, Map.put(claims, "sv", version)}
  def build_claims(claims, _resource, _opts), do: {:ok, claims}

  # Tell Guardian how to turn the subject back into a resource
  @impl true
  def resource_from_claims(%{"sub" => id} = claims) do
    case Bacon8.Accounts.get_user(id) do
      nil -> {:error, :not_found}
      user -> if Bacon8.Accounts.Sessions.current?(user, claims["sv"]), do: {:ok, user}, else: {:error, :session_ended}
    end
  end
  def resource_from_claims(_), do: {:error, :no_claims}
end
