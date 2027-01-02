defmodule BezgelorProtocol.Packets.World.ServerQuestListTest do
  @moduledoc "ServerQuestInit's QuestObjectiveId: the row drawn for a work order, 0 for other quests."
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerQuestList

  defp first_active(quest) do
    {:ok, writer} = ServerQuestList.write(%ServerQuestList{active: [quest]}, PacketWriter.new())
    reader = writer |> PacketWriter.flush_bits() |> PacketWriter.to_binary() |> PacketReader.new()
    {:ok, 0, reader} = PacketReader.read_uint32(reader)
    {:ok, 0, reader} = PacketReader.read_uint32(reader)
    {:ok, 1, reader} = PacketReader.read_uint32(reader)
    {:ok, quest_id, reader} = PacketReader.read_bits(reader, 15)
    {:ok, state, reader} = PacketReader.read_bits(reader, 4)
    {:ok, row, reader} = PacketReader.read_uint32(reader)
    {:ok, flags, _reader} = PacketReader.read_uint32(reader)
    {quest_id, state, row, flags}
  end

  test "an active quest carries its drawn row" do
    quest = %{
      quest_id: 10_348,
      state: 1,
      quest_objective_id: 20_279,
      flags: 2,
      objectives: [3],
      timer: 0
    }

    assert first_active(quest) == {10_348, 1, 20_279, 2}
  end

  test "a quest that draws none carries 0" do
    assert first_active(%{quest_id: 3480, state: 1, flags: 2, objectives: [0, 375]}) ==
             {3480, 1, 0, 2}
  end

  test "the time left of the quest, then of each objective, 0 for what has none" do
    quest = %{quest_id: 6485, state: 1, flags: 2, objectives: [1, 0], timer: 7, objective_timers: [0, 45_000]}
    {:ok, writer} = ServerQuestList.write(%ServerQuestList{active: [quest]}, PacketWriter.new())
    reader = writer |> PacketWriter.flush_bits() |> PacketWriter.to_binary() |> PacketReader.new()

    # the three counts, then the quest: id and state, row, flags, count and the two counts of progress
    {:ok, _, reader} = PacketReader.read_bits(reader, 96)
    {:ok, _, reader} = PacketReader.read_bits(reader, 19)
    {:ok, _, reader} = PacketReader.read_bits(reader, 160)
    assert {:ok, 7, reader} = PacketReader.read_uint32(reader)
    assert {:ok, 0, reader} = PacketReader.read_uint32(reader)
    assert {:ok, 45_000, _reader} = PacketReader.read_uint32(reader)
  end
end
