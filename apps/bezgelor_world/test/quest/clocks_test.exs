defmodule BezgelorWorld.Quest.ClocksTest do
  @moduledoc "The time limits of quests and steps (Quest2, QuestObjective maxTimeAllowedMS), on the client's own rows."
  use ExUnit.Case, async: true

  alias BezgelorProtocol.Packets.World.{ServerQuestList, ServerQuestStateChange}
  alias BezgelorWorld.Quest.{Clocks, Info, QuestLog}

  # "Unstable Accelerite": pick it up (0), then 60 s to get it to the village (1).
  @accelerite 6485
  # "Ale's Cold in Love and War": four collections (0-3), the return to the giver (4) and, optional and with flag 1
  # alone, the return "before time runs out for an extra bonus" (5), 130 s.
  @ale 9647
  # "Absolute Delivery": the quest itself has 600 s, no step has any.
  @delivery 9419
  # "The Sunken Temple", whose script runs the 120 s of its step 1 itself.
  @temple 6794

  @now 1_000_000_000_000

  defp log(id, objectives, clocks \\ nil) do
    quest = %{id: id, state: 1, flags: 2, objectives: objectives, reset: nil}
    QuestLog.new([if(clocks, do: Map.put(quest, :clocks, clocks), else: quest)])
  end

  defp info(id) do
    {:ok, info} = Info.get(id)
    info
  end

  defp clocks({log, _changed}, id), do: clocks(log, id)
  defp clocks(%QuestLog{quests: quests}, id), do: Map.get(quests[id], :clocks)

  defp full(id), do: Enum.map(info(id).objectives, &Info.max_progress/1)

  test "a step's clock starts when the step opens, once, and goes when it is done" do
    assert {_, []} = QuestLog.wind(log(@accelerite, [0, 0]), @now)

    assert {wound, [%{id: @accelerite, clocks: %{1 => at}}]} =
             QuestLog.wind(log(@accelerite, [1, 0]), @now)

    assert at == @now + 60_000
    # the next change of the log leaves it alone
    assert {^wound, []} = QuestLog.wind(wound, @now + 30_000)

    done = put_in(wound.quests[@accelerite].objectives, [1, 1])
    assert {done, [_]} = QuestLog.wind(done, @now + 30_000)
    assert clocks(done, @accelerite) == nil
  end

  test "a quest's own clock starts with the quest" do
    assert log(@delivery, [0, 0]) |> QuestLog.wind(@now) |> clocks(@delivery) == %{
             quest: @now + 600_000
           }

    {log, _} = QuestLog.wind(log(@delivery, [0, 0]), @now)
    assert {:ok, ^log, []} = QuestLog.run_out(log, @now + 599_999)

    assert {:ok, %{quests: %{@delivery => %{state: 4}}}, _} =
             QuestLog.run_out(log, @now + 600_000)
  end

  test "a limit its script runs has no clock here" do
    assert {_, []} = QuestLog.wind(log(@temple, [1, 0, 0, 0, 0, 0]), @now)
  end

  test "a step with flag 1 alone opens with the step before it, as the client has it" do
    steps = full(@ale)
    quest = fn objectives -> %{state: 1, objectives: objectives} end
    nothing = List.duplicate(0, 6)
    collected = Enum.take(steps, 4) ++ [0, 0]

    # the return waits for the four collections, and its bonus for the return
    refute Clocks.open?(quest.(nothing), info(@ale), 4)
    refute Clocks.open?(quest.(nothing), info(@ale), 5)
    assert Clocks.open?(quest.(collected), info(@ale), 4)
    assert Clocks.open?(quest.(collected), info(@ale), 5)

    assert {_, []} = QuestLog.wind(log(@ale, nothing), @now)
    assert log(@ale, collected) |> QuestLog.wind(@now) |> clocks(@ale) == %{5 => @now + 130_000}
  end

  test "a required step whose time runs out fails the quest, which starts from nothing when it is taken again" do
    {log, _} = QuestLog.wind(log(@accelerite, [1, 0]), @now)
    assert {:ok, ^log, []} = QuestLog.run_out(log, @now + 59_999)

    assert {:ok, failed, events} = QuestLog.run_out(log, @now + 60_000)
    assert %{state: 4, objectives: [0, 0]} = quest = failed.quests[@accelerite]
    refute is_map_key(quest, :clocks)
    assert {:send, %ServerQuestStateChange{quest_id: @accelerite, state: 4}} in events
    assert {:save, quest} in events

    # once
    assert {:ok, ^failed, []} = QuestLog.run_out(failed, @now + 90_000)
    {:ok, again, _} = QuestLog.add(failed, info(@accelerite))
    assert {_, []} = QuestLog.wind(again, @now + 90_000)
  end

  test "an optional step whose time runs out closes, and the quest is finished without it" do
    collected = Enum.take(full(@ale), 4) ++ [0, 0]
    past = System.system_time(:millisecond) - 1
    late = log(@ale, collected, %{5 => past})

    assert {:ok, ^late, []} = QuestLog.run_out(late)
    # the expired clock stays: it is what keeps the step shut
    assert {^late, []} = QuestLog.wind(late)
    refute QuestLog.objective_active?(late, @ale, 5)

    bonus = Enum.at(info(@ale).objectives, 5).id

    assert {:ok, ^late, []} =
             QuestLog.objective_update_matching(late, fn _q, o -> o.id == bonus end, 1)

    return = Enum.at(info(@ale).objectives, 4).id
    {:ok, done, _} = QuestLog.objective_update_matching(late, fn _q, o -> o.id == return end, 1)
    assert %{state: 2, objectives: [_, _, _, _, 1, 0]} = done.quests[@ale]

    # in time, the bonus is done with the return, as the other optional steps are
    {:ok, done, _} =
      log(@ale, collected, %{5 => past + 60_000})
      |> QuestLog.objective_update_matching(fn _q, o -> o.id == return end, 1)

    assert %{state: 2, objectives: [_, _, _, _, 1, 1]} = done.quests[@ale]
  end

  test "the login's list has the milliseconds left" do
    at = System.system_time(:millisecond) + 45_000

    assert %ServerQuestList{active: [quest]} =
             QuestLog.init_packet(log(@accelerite, [1, 0], %{1 => at}))

    assert quest.timer == 0
    assert [0, left] = quest.objective_timers
    assert left in 44_000..45_000
  end
end
