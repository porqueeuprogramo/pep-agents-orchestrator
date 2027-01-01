#!/usr/bin/env python3
"""Match an account/project nickname and an environment against the profiles
defined in the local AWS config file, so the pep-cloud-access skill doesn't have to
guess or hardcode profile names (which drift as people add/rename profiles).

Usage:
    find_aws_profile.py                        # list every profile found
    find_aws_profile.py <account_hint> <env>    # rank profiles by relevance

A profile "matches" a hint when the hint's tokens (split on -, _, spaces)
show up in the profile name, case-insensitively. Both the account hint and
the environment hint are scored independently so a profile only needs to
loosely relate to what the user said - the skill is expected to show the
ranked candidates to the user and let them confirm/pick, not auto-select.
"""
import configparser
import os
import re
import sys

CONFIG_PATH = os.environ.get("AWS_CONFIG_FILE", os.path.expanduser("~/.aws/config"))


def load_profiles(path):
    """Parse profile sections out of an AWS config file.

    configparser chokes on duplicate/odd section names in these files
    (e.g. a stray "[team_prod_default]" section without the "profile "
    prefix), so we parse section headers by hand instead of trusting
    configparser's section semantics.
    """
    profiles = []
    current = None
    if not os.path.exists(path):
        return profiles
    with open(path) as f:
        for line in f:
            line = line.strip()
            header = re.match(r"^\[(.+)\]$", line)
            if header:
                name = header.group(1).strip()
                if name.startswith("profile "):
                    name = name[len("profile "):].strip()
                if name.startswith("sso-session"):
                    current = None
                    continue
                current = {"name": name, "sso_account_id": None, "region": None}
                profiles.append(current)
                continue
            if current is None:
                continue
            kv = re.match(r"^(\w+)\s*=\s*(.+)$", line)
            if kv and kv.group(1) in ("sso_account_id", "region"):
                current[kv.group(1)] = kv.group(2).strip()
    return profiles


def tokens(s):
    return [t for t in re.split(r"[-_\s]+", s.lower()) if t]


def score(profile_name, hint_tokens):
    name_tokens = tokens(profile_name)
    name_blob = profile_name.lower()
    hits = 0
    for t in hint_tokens:
        if t in name_tokens or t in name_blob:
            hits += 1
    return hits


def main():
    profiles = load_profiles(CONFIG_PATH)
    if not profiles:
        print(f"No profiles found in {CONFIG_PATH}")
        sys.exit(1)

    if len(sys.argv) == 1:
        for p in profiles:
            print(f"{p['name']:<40} account_id={p['sso_account_id'] or '-':<14} region={p['region'] or '-'}")
        return

    if len(sys.argv) != 3:
        print("Usage: find_aws_profile.py [<account_hint> <environment_hint>]")
        sys.exit(1)

    account_hint, env_hint = sys.argv[1], sys.argv[2]
    account_tokens = tokens(account_hint)
    env_tokens = tokens(env_hint)

    ranked = []
    for p in profiles:
        a_score = score(p["name"], account_tokens)
        e_score = score(p["name"], env_tokens)
        total = a_score + e_score
        if total > 0:
            ranked.append((total, a_score, e_score, p))

    ranked.sort(key=lambda r: r[0], reverse=True)

    if not ranked:
        print(f"No profile name matched '{account_hint}' / '{env_hint}'. All profiles:")
        for p in profiles:
            print(f"{p['name']:<40} account_id={p['sso_account_id'] or '-':<14} region={p['region'] or '-'}")
        return

    top_score = ranked[0][0]
    # Only surface profiles as close to the best match as possible, so the
    # user isn't asked to scan a full unranked dump of every profile.
    shortlist = [r for r in ranked if r[0] >= top_score - 1][:6]

    print(f"Candidates for account='{account_hint}' environment='{env_hint}':")
    for total, a_score, e_score, p in shortlist:
        print(f"{p['name']:<40} account_id={p['sso_account_id'] or '-':<14} region={p['region'] or '-':<12} "
              f"(account_match={a_score}, env_match={e_score})")


if __name__ == "__main__":
    main()
