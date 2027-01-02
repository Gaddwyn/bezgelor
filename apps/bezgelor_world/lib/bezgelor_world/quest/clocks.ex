defmodule BezgelorWorld.Quest.Clocks do
  @moduledoc """
  The time limits of quests: Quest2 and QuestObjective `maxTimeAllowedMS`.

  The client (WildStar64.exe 16042) runs the clocks it shows by itself, from the same columns:

    * the quest's starts with the accept, and so does the clock of each step that is open then (0x140611310);
    * the clock of any other step starts when a step before it is done and it is open, once (0x1405fb8c0);
    * a step is open (0x140553790) when it has flag 2 and every required step before it is done; when it has flag 1
      alone and every step before it is done or open; and always without either flag;
    * the login's quest list has the milliseconds *left* of each (0x1406118a0: start = now + value - limit), 0 for
      a clock that does not run.

  At zero the client only shows 0: the server says what happens. Here the quest of a required step fails (Botched,
  as a script's `{:fail_quest, ...}`), and an optional step closes: it cannot be done any more, and the quest is
  finished without it. That, and that a clock runs on while the player is away, is our own choice
  (docs/design/designed-values.md, Quests, "Time limits").

  A quest keeps its clocks in `:clocks`, `%{index | :quest => when it runs out}`, in wall-clock milliseconds: they mean
  the same after a relog. Only an Accepted quest has any.
  """

  import Bitwise

  alias BezgelorWorld.Quest.Info

  @accepted 1

  # Steps whose script runs the limit itself, and does more at its end: The Sunken Temple, the Caretaker's questions
  # (two quests), which begin again, and the colour game of Data Mining, whose session ends and not the quest.
  @scripted [11_491, 17_753, 18_821, 13_554]

  @type key :: non_neg_integer() | :quest
  @type clocks :: %{key() => integer()}

  @doc "The quest with the clocks it has to have at `now`: new steps' started, those of steps done or shut dropped."
  @spec wind(map(), Info.t(), integer()) :: map()
  def wind(%{state: @accepted} = quest, info, now) do
    running = Map.get(quest, :clocks, %{})

    clocks =
      for {key, limit} <- limits(quest, info), into: %{} do
        {key, Map.get(running, key, now + limit)}
      end

    put(quest, clocks)
  end

  def wind(quest, _info, _now), do: Map.delete(quest, :clocks)

  defp put(quest, clocks) when clocks == %{}, do: Map.delete(quest, :clocks)
  defp put(quest, clocks), do: Map.put(quest, :clocks, clocks)

  # `{key, limit}` of what has a limit and runs now.
  defp limits(quest, info) do
    whole = for limit when limit > 0 <- [Info.field(info, :maxTimeAllowedMS)], do: {:quest, limit}

    steps =
      for {%{time_ms: limit} = o, index} when limit > 0 <- Enum.with_index(info.objectives),
          o.id not in @scripted,
          not done?(quest, o, index),
          open?(quest, info, index),
          do: {index, limit}

    whole ++ steps
  end

  @doc "Is step `index` open as the client has it (0x140553790)?"
  @spec open?(map(), Info.t(), non_neg_integer()) :: boolean()
  def open?(quest, info, index) do
    before = info.objectives |> Enum.take(index) |> Enum.with_index()
    flags = Enum.at(info.objectives, index).flags

    cond do
      (flags &&& 2) != 0 ->
        Enum.all?(before, fn {o, i} -> Info.optional?(o) or done?(quest, o, i) end)

      (flags &&& 1) != 0 ->
        Enum.all?(before, fn {o, i} -> done?(quest, o, i) or open?(quest, info, i) end)

      true ->
        true
    end
  end

  defp done?(quest, objective, index),
    do: Enum.at(quest.objectives, index, 0) >= Info.max_progress(objective)

  @doc "Has the time of step `index` run out?"
  @spec out?(map(), key(), integer()) :: boolean()
  def out?(quest, key, now \\ now()) do
    case quest do
      %{clocks: %{^key => at}} -> at <= now
      _ -> false
    end
  end

  @doc "Has a limit run out that fails the quest: its own, or a required step's?"
  @spec failed?(map(), Info.t(), integer()) :: boolean()
  def failed?(quest, info, now) do
    Enum.any?(Map.get(quest, :clocks, %{}), fn
      {:quest, at} -> at <= now
      {index, at} -> at <= now and not Info.optional?(Enum.at(info.objectives, index))
    end)
  end

  @doc "Milliseconds left of a clock, as the client reads them; 0 when it does not run."
  @spec left(map(), key(), integer()) :: non_neg_integer()
  def left(quest, key, now) do
    case quest do
      %{clocks: %{^key => at}} -> max(at - now, 0)
      _ -> 0
    end
  end

  @doc "When the next of `quests` runs out after `now`, or nil."
  @spec next(Enumerable.t(), integer()) :: integer() | nil
  def next(quests, now) do
    for(quest <- quests, {_key, at} <- Map.get(quest, :clocks, %{}), at > now, do: at)
    |> Enum.min(fn -> nil end)
  end

  @doc "The wall clock, in milliseconds."
  @spec now() :: integer()
  def now, do: System.system_time(:millisecond)
end
