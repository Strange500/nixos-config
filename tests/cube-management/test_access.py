"""Evaluate Cube's effective access policy, including negative privilege checks."""
import json
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class CubeManagementAccess(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        expression = r'''c: {
          user = c.users.users.hermes or null;
          ssh = c.services.openssh.settings;
          sshExtra = c.services.openssh.extraConfig;
          sudo = c.security.sudo.extraRules;
          trusted = c.nix.settings.trusted-users;
          comin = c.services.comin;
          unit = c.systemd.services.comin.serviceConfig;
        }'''
        result = subprocess.run(
            ["nix", "--extra-experimental-features", "nix-command flakes",
             "eval", "--json", ".#nixosConfigurations.Cube.config",
             "--apply", expression],
            cwd=ROOT, text=True, capture_output=True, check=True,
        )
        cls.policy = json.loads(result.stdout)

    def test_existing_assistant_key_and_ssh_only_account(self):
        user = self.policy["user"]
        self.assertIsNotNone(user, "Cube must provision the assistant account")
        self.assertTrue(user["isNormalUser"])
        self.assertEqual(user["hashedPassword"], "!")
        keys = user["openssh"]["authorizedKeys"]["keys"]
        self.assertEqual(len(keys), 1)
        server = (ROOT / "modules/server/misc/hermes.nix").read_text()
        self.assertIn(keys[0], server, "Reuse the existing assistant identity")
        self.assertIn("hermes", self.policy["ssh"]["AllowUsers"])
        self.assertFalse(self.policy["ssh"]["PasswordAuthentication"])
        self.assertIn("Match User hermes\n  AuthenticationMethods publickey\nMatch all",
                      self.policy["sshExtra"])

    def test_no_general_root_or_trusted_nix_access(self):
        user = self.policy["user"]
        self.assertIsNotNone(user, "Cube must provision the assistant account")
        self.assertEqual(user["extraGroups"], ["systemd-journal"])
        self.assertNotIn("hermes", self.policy["trusted"])
        self.assertNotIn("*", self.policy["trusted"])
        rules = [r for r in self.policy["sudo"] if "hermes" in r["users"]
                 or set(r["groups"]) & set([user["group"]] + user["extraGroups"])]
        self.assertEqual(len(rules), 1)
        self.assertEqual(rules[0]["runAs"], "root:root")
        self.assertEqual(rules[0]["commands"], [
            {"command": "/run/current-system/sw/bin/systemctl restart comin.service",
             "options": ["NOPASSWD", "NOSETENV"]},
            {"command": "/run/current-system/sw/bin/systemctl reboot",
             "options": ["NOPASSWD", "NOSETENV"]},
        ])

    def test_deployment_stays_on_existing_reviewed_main(self):
        comin = self.policy["comin"]
        self.assertTrue(comin["enable"])
        self.assertEqual(len(comin["remotes"]), 1)
        remote = comin["remotes"][0]
        self.assertEqual(remote["url"], "https://github.com/Strange500/nixos-config.git")
        self.assertEqual(remote["branches"]["main"]["name"], "main")
        self.assertNotIn("User", self.policy["unit"])


if __name__ == "__main__":
    unittest.main()
