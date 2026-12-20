defmodule BezgelorWorld.Spell.ReorientDashTest do
  @moduledoc """
  GitHub #2441: the Spellslinger AMP Reorient (Spell4 57067), "Dashing restores 33% Endurance, and grants an
  immunity to Daze". Its row 136032 is a Proc on trigger 124 (the holder dashed) casting 57070: Daze
  removed (row 136037, while dazed), +165 Endurance (181119) and a 2 s marker (209813). The server fired
  no trigger 124, so a dash did none of it.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorWorld.Zone.Instance

  @pos {1000.0, 10.0, 1000.0}

  defp info(ctx), do: zone_state(ctx.zone).player_info[ctx.player]

  defp has?(ctx, spell4_id),
    do:
      info(ctx) |> Map.get(:auras, %{}) |> Map.values() |> Enum.any?(&(&1.spell4_id == spell4_id))

  defp endurance(ctx), do: get_in(info(ctx), [:vitals, 5]) || 0

  setup do
    {zone, _world_id} = start_zone()

    player =
      enter_player(zone, 1, position: @pos, health: 100_000, class: 7, level: 50, report: false)

    {:ok, zone: zone, player: player}
  end

  test "with Reorient, a dash restores Endurance and puts on the marker", ctx do
    Instance.cast_spell(ctx.zone, ctx.player, %{
      spell4_id: 57_067,
      target_id: ctx.player,
      user_initiated: false
    })

    eventually(fn -> has?(ctx, 57_067) end, 2_000, "the AMP's passive is not on")

    Instance.change_vital(ctx.zone, ctx.player, 5, -400)
    eventually(fn -> endurance(ctx) < 200 end, 2_000, "Endurance did not drop")
    low = endurance(ctx)

    Instance.mobility(ctx.zone, ctx.player, {:dash, 1})
    eventually(fn -> has?(ctx, 57_070) end, 2_000, "no Reorient marker after the dash")
    assert endurance(ctx) >= low + 165 - 20
  end

  test "without the AMP a dash puts on nothing", ctx do
    Instance.mobility(ctx.zone, ctx.player, {:dash, 1})
    Process.sleep(500)
    refute has?(ctx, 57_070)
  end
end
