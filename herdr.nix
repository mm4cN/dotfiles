{ herdr }:

{ pkgs, ... }:

let
  herdrPkg =
    herdr.packages.${pkgs.stdenv.hostPlatform.system}.default;

  herdrSkill = pkgs.runCommand "herdr-skill" {} ''
    mkdir -p "$out"
    ${herdrPkg}/bin/herdr --skill > "$out/SKILL.md"
    test -s "$out/SKILL.md"
  '';

  skills = {
    herdr = herdrSkill;
    multiagent = ./agent-skills/multiagent;
    code-review = ./agent-skills/code-review;
    exploration = ./agent-skills/exploration;
    implementation-planning = ./agent-skills/implementation-planning;
    knowledge-curator = ./agent-skills/knowledge-curator;
  };

  skillTargets = [
    ".claude/skills"
    ".agents/skills"
    ".copilot/skills"
    ".codex/skills"
  ];

  nvimSkills = pkgs.linkFarm "nvim-agent-skills" (
    pkgs.lib.mapAttrsToList
      (name: source: {
        inherit name;
        path = source;
      })
      skills
  );

  skillFiles = builtins.listToAttrs (
    pkgs.lib.concatMap
      (target:
        pkgs.lib.mapAttrsToList
          (name: source: {
            name = "${target}/${name}";
            value = { inherit source; };
          })
          skills)
      skillTargets
  );

in {
  home.packages = [
    herdrPkg
  ];

  home.file = skillFiles // {
    ".local/share/nvim/agent-skills".source = nvimSkills;
  };
}
