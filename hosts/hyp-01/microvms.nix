{
  inputs,
  lib,
  pkgs,
  config,
  ...
}:
let
  vmNames = builtins.attrNames config.microvm.vms;

  # Read the guests' evaluated CIDs so the host-side SSH probe can use the
  # systemd AF_VSOCK address advertised by the guest's serial console.
  vmCIDs = lib.mapAttrsToList (
    name: _:
    let
      cid = inputs.self.nixosConfigurations.${name}.config.doofnet.microvm.cid;
    in
    {
      inherit name cid;
    }
  ) config.microvm.vms;

  vmCidCases = lib.concatMapStringsSep "\n" (vm: "${vm.name}) cid=${toString vm.cid} ;;") vmCIDs;

  restartMicrovms = pkgs.writeShellApplication {
    name = "restart-microvms";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.openssh
      pkgs.systemd
    ];
    text = ''
      valid_vms=(${lib.concatStringsSep " " vmNames})
      timeout_seconds=300
      poll_interval=5

      usage() {
        echo "Usage: restart-microvms [vm-name ...]"
        echo "With no VM names, restarts all microVMs in name order."
        echo "Available VMs: ''${valid_vms[*]}"
      }

      if [[ "''${EUID}" -ne 0 ]]; then
        echo "Run this command as root, for example: sudo restart-microvms" >&2
        exit 1
      fi

      if [[ "''${1:-}" == "-h" || "''${1:-}" == "--help" ]]; then
        usage
        exit 0
      fi

      if [[ $# -eq 0 ]]; then
        vms=("''${valid_vms[@]}")
      else
        vms=("$@")
      fi

      restarted=0
      skipped=0

      for vm in "''${vms[@]}"; do
        valid=0
        for candidate in "''${valid_vms[@]}"; do
          if [[ "$vm" == "$candidate" ]]; then
            valid=1
            break
          fi
        done

        if [[ "$valid" -eq 0 ]]; then
          echo "Unknown microVM: $vm" >&2
          usage >&2
          exit 2
        fi
      done

      for vm in "''${vms[@]}"; do
        unit="microvm@$vm.service"

        if ! systemctl is-active --quiet "$unit"; then
          echo "$vm is not running; skipping."
          ((skipped += 1))
          continue
        fi

        echo "Restarting $vm..."

        if ! systemctl restart "$unit"; then
          echo "Failed to restart $vm; stopping." >&2
          systemctl status --no-pager "$unit" >&2 || true
          exit 1
        fi

        case "$vm" in
          ${vmCidCases}
        esac

        deadline=$((SECONDS + timeout_seconds))
        while true; do
          # Guest SSH may reject the unauthenticated probe, but that still
          # proves sshd is accepting connections. No guest login key is needed.
          if probe_output=$(ssh \
            -o BatchMode=yes \
            -o ConnectTimeout=5 \
            -o GSSAPIAuthentication=no \
            -o HostbasedAuthentication=no \
            -o KbdInteractiveAuthentication=no \
            -o PasswordAuthentication=no \
            -o PubkeyAuthentication=no \
            -o StrictHostKeyChecking=no \
            -o UserKnownHostsFile=/dev/null \
            "vsock%$cid" true 2>&1); then
            break
          elif [[ "$probe_output" == *"Permission denied"* ]]; then
            break
          fi

          if ! systemctl is-active --quiet "$unit"; then
            echo "$vm stopped while waiting for guest readiness; stopping." >&2
            systemctl status --no-pager "$unit" >&2 || true
            exit 1
          fi

          if (( SECONDS >= deadline )); then
            echo "Timed out after ''${timeout_seconds}s waiting for $vm over VSOCK; stopping." >&2
            echo "Last probe result: $probe_output" >&2
            systemctl status --no-pager "$unit" >&2 || true
            exit 1
          fi

          sleep "$poll_interval"
        done

        echo "$vm is responding over VSOCK."
        ((restarted += 1))
      done

      echo "Finished: $restarted restarted and responding; $skipped inactive VM(s) skipped."
    '';
  };

  # Collect the CID for each declared VM by reading the guest's evaluated config
  # via inputs.self. This gives us host-side visibility across all guests so we
  # can assert uniqueness at evaluation time (i.e. during nix flake check).
  # Group VMs by CID value - any group with more than one entry is a duplicate.
  cidGroups = lib.groupBy (vm: toString vm.cid) vmCIDs;
  duplicates = lib.filterAttrs (_: vms: builtins.length vms > 1) cidGroups;

  # Build a human-readable description of each conflicting CID.
  duplicateMsg = lib.concatStringsSep ", " (
    lib.mapAttrsToList (
      cid: vms: "CID ${cid} used by ${lib.concatMapStringsSep " and " (vm: vm.name) vms}"
    ) duplicates
  );
in
{
  assertions = [
    {
      assertion = duplicates == { };
      message = "Duplicate microVM CIDs on hyp-01: ${duplicateMsg}";
    }
  ];

  # RestartIfChanged is required, otherwise hyp-01 cleans up the Nix Store and
  # stuff breaks in the VMs
  microvm.vms = {
    afp-01 = {
      flake = inputs.self;
      restartIfChanged = false;
    };
    ns-02 = {
      flake = inputs.self;
      restartIfChanged = true;
    };
    hs-01 = {
      flake = inputs.self;
      restartIfChanged = false;
    };
    web-01 = {
      flake = inputs.self;
      restartIfChanged = false;
    };
    mx-01 = {
      flake = inputs.self;
      restartIfChanged = false;
    };
    grf-01 = {
      flake = inputs.self;
      restartIfChanged = false;
    };
    fvtt-01 = {
      flake = inputs.self;
      restartIfChanged = false;
    };
  };

  # Make the persistent folders for VMs
  systemd.tmpfiles.rules = lib.concatMap (vm: [
    "d /srv/data/persist/microvms/${vm} 0755 root root -"
  ]) vmNames;

  # Backup persistent folders
  services.borgmatic.settings.source_directories = [ "/srv/data/persist/microvms" ];

  environment.systemPackages = [ restartMicrovms ];
}
