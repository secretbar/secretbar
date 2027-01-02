# Spec: the small defects of the command

**Status:** done, except T007 (by hand). **Created:** 2027-01-02

## Problem

The review of all code (051) left defects in `bin/secret` that are not severe alone. Two of them
touch the safety rules: the confirmation of `secret gh` did not show where the value goes, and a
stopped `secret run --mask` left its command at work.

## Requirements

- **FR-001** The window of `secret gh` always shows the target. Without `-R`, `-o` or `-u` the command
  finds the repository of the folder (`GH_REPO` first) and gives it to `gh` as `-R`. No repository is
  an error.
- **FR-002** `secret gh` refuses `-b` and `-f` also in one word with other text: `-bTEXT`, `-ubTEXT`.
- **FR-003** SIGTERM and SIGHUP to `secret run` go to CMD if the output is masked or there is a jar.
  The output of CMD stays masked to its end. The exit code is the one of CMD. Ctrl-C, stdin and the
  terminal work as before.
- **FR-004** `run --update` puts only the changes of CMD into the stored jar. Cookies that another
  command stored in that time stay. If the jar cannot be read again, a warning says so.
- **FR-005** `gen -l 032` makes 32 characters. Before, bash read an octal number and did not stop.
- **FR-006** The hidden input on a terminal keeps the spaces at the ends, as the window does.
- **FR-007** A secret that expired yesterday gives the warning also after a day with 23 hours.
- **FR-008** `mv -f OLD NEW` removes the Passwords link of the replaced NEW when OLD has no link.
  Else the next push sends the new value to the site of the old one.
- **FR-009** `safari fetch --data-stdin` sends the line breaks at the end of the body.
- **FR-010** `lock` with a missing or failed store helper is an error, not "locked".
- **FR-011** `log -n` without a number says what is wrong.

## Limits

- FR-004 has no lock: two commands that write the jar in the same moment can still lose a change.
- FR-004 reads the jar a second time when CMD changed a cookie. After the end of the grace time this
  can show Touch ID again.
