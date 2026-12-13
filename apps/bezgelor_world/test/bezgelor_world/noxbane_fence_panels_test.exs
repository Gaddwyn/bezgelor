defmodule BezgelorWorld.NoxbaneFencePanelsTest do
  @moduledoc """
  GitHub #1780 (report 2344): Leave No Man Behind (4799), "Hack Fence Control Panels to free captive Exiles"
  (objective 6692, count 10). The capture has six Fence Control Panels (22429) at the six fences of Noxbane
  Prison Camp, with QuestChecklistIdx 0 to 5; the designed spawns topped them up to ten with four more on the
  ring round the marker, between the fences, which players found scattered about the camp. The objective is no
  longer topped up (`NO_TOP_UP` in tools/designed_spawns/generate.py): the respawn covers the count.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Zone.Creatures

  @panel 22_429

  test "the camp has the six captured Fence Control Panels and no designed extra" do
    {:ok, defs, designed} = Creatures.world_spawn_defs(51)
    panels = for d <- defs, d.creature_id == @panel, do: d

    assert length(panels) == 6
    assert Enum.all?(panels, &(&1 not in designed))
    assert panels |> Enum.map(& &1.quest_checklist_idx) |> Enum.uniq() |> Enum.sort() == [0, 1, 2, 3, 4, 5]
  end
end
