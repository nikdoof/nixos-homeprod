{
  pkgs,
  ...
}:

{
  security.sudo.extraRules = [
    {
      users = [ "nikdoof" ];
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  users = {
    defaultUserShell = pkgs.zsh;
    users.nikdoof = {
      isNormalUser = true;
      extraGroups = [
        "wheel"
      ];
      hashedPassword = "$y$j9T$aDRuJzalAuPqielQz24Rx0$Y/fAk5cnSNrADjDoqbtEC58QWzR0QrKOODUJ56ZSGP/";
      shell = pkgs.zsh;
      openssh.authorizedKeys.keys = [
        "ecdsa-sha2-nistp384 AAAAE2VjZHNhLXNoYTItbmlzdHAzODQAAAAIbmlzdHAzODQAAABhBHSVzkDgk+TLTYlPsi+2hlnFD3NsUhNoy+LNsaWdZD5F/t9KlOVdU1wf+7FlzsuJQIQN/t0nxqSQtooIeNODnlNE0MbzhVXWMDTefVOhs2hg6MlWue1Dqh+8Bz/l0PVdZQ== andy@tensixtyone.com - SSH access"
      ];
    };
  };
}
