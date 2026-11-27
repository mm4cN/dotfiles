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
  };

  skillTargets = [
    ".claude/skills"
    ".agents/skills"
    ".copilot/skills"
  ];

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

  home.file = skillFiles;
}
