defmodule Bacon8.Ground.Save do
  @moduledoc "A zone's whole ground kept under a name (`Bacon8.Ground.Saves`, `game_grounds`)."
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "game_grounds" do
    field :game_slug, :string
    field :zone, :string
    field :kind, :string, default: "save"
    field :name, :string
    field :who, :string
    field :by, Ecto.UUID
    field :made, :map, default: %{}
    field :samples, :integer
    field :size_m, :float
    field :x0, :float
    field :z0, :float
    field :lo, :float
    field :hi, :float
    field :step, :float
    field :sea, :float
    field :heights, :binary
    field :paint, :binary
    field :water, :binary
    field :preview, :binary
    timestamps(type: :utc_datetime)
  end

  def name_changeset(save, name) do
    save
    |> cast(%{name: name}, [:name])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name])
    |> validate_length(:name, max: 60)
  end
end
