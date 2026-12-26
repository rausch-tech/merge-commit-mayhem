// Chaos agents know each other. The server names the others in
// private_state.chaosMates; the list is always empty for the release team.

/** Display names for mate ids, in roster order. Unknown ids are skipped. */
export function mateNames(ids, roster) {
  const wanted = new Set(ids || []);
  return (roster || []).filter((p) => wanted.has(p.id)).map((p) => p.name);
}

/** One line for role card and menu, "" for the release team. */
export function matesLine(team, names) {
  if (team !== "chaos_agents") return "";
  if (!names.length) return "Du bist der einzige Chaos-Agent.";
  return names.length === 1
    ? `Mit dir im Bunde: ${names[0]}`
    : `Mit dir im Bunde: ${names.slice(0, -1).join(", ")} und ${names.at(-1)}`;
}
