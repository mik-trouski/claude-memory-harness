#!/usr/bin/env python3
"""PreToolUse hook (Bash): git commands that write history, publish or discard work, and file deletion, ask the user first.

Asks for:
  - git commit, merge, pull, rebase, cherry-pick, revert, am, filter-branch, filter-repo, update-ref, push, reset,
    clean, restore (not `restore --staged`), rm (not `--cached`), checkout of files or with -f / -B,
    switch -f / -C / --force-create / --discard-changes, stash drop | clear, reflog expire | delete,
    branch -D / -M / -C / -f / --force, tag -d / --delete / -f / --force — not for --dry-run or --help.
    Long options count in any abbreviation git accepts (`--del`, `--forc`);
  - deleting the assistant's own files — memory/, cos/, CLAUDE.md, CLAUDE.local.md, identity.md, user-profile.md,
    .claude/, scripts/, tests/, or a folder that holds them — with rm, unlink, rmdir, shred, trash, trash-put,
    `gio trash`, `find … -delete`, `find … -exec|-ok rm`, or `rsync --delete` into them. Temp files, build output
    and anything outside the folder delete without a question;
  - moving those files out of the assistant's folder: mv (also from find or xargs), `rsync --remove-source-files`.
    A move inside the folder — a rename, a note into memory/archive/ — passes.

Why a hook and not only permission rules: `Bash(git commit:*)` compares the start of the command, so
`git -C repo commit` slips past it (measured; wildcards did not help). This hook finds the program and the
git subcommand in each command of a compound line — `a && b`, `a; b`, pipes, subshells, `$(…)`, `bash -c "…"`,
`eval`, if/then, a script fed to a shell through a heredoc — and answers "ask": Claude Code asks the user in
every mode, bypass included (measured); in `claude -p` nobody can answer, so the command is refused.

Writes to the assistant's own rules and guards through the shell are not guessed from the command text
here — that is an arms race with shell syntax. watch-protected.py compares those files before and after
each Bash call instead.

Not covered: git aliases (`git -c alias.m=merge m`, aliases in git config), `gc --prune`, `replace`,
`fetch … src:dst -f`, `worktree add -B`, and git run from another program; overwriting a file in place
(`> file`, truncate, cp or mv onto it) — from the command text it looks the same as an ordinary edit.

Insurance against accidents, not a lock: `python3 -c "…"` can still delete anything. A crash lets the
command through (exit 0) — breaking every Bash call would be worse; the `git commit|push|reset|clean`
permission rules still apply (deletion has none: a prefix rule would ask on every `rm`). HARNESS_GUARD_STRICT=1 re-raises (tests).
"""
import json, os, re, shlex, sys

GIT_ALWAYS = {"commit", "merge", "pull", "rebase", "cherry-pick", "revert", "am", "filter-branch", "filter-repo",
              "update-ref", "push", "reset", "clean"}
GIT_VALUE_OPTS = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--config-env", "--exec-path"}
DELETERS = {"rm", "unlink", "rmdir", "shred", "trash", "trash-put"}
MV_TARGET = re.compile(r"^(?:-[A-RU-Za-su-z]*t|--t[a-z-]*=)(.*)$")  # GNU: -t DIR, -tDIR, -ft DIR, --target-directory=DIR
MV_VALUE = re.compile(r"^(?:-[A-RU-Za-su-z]*[tS]|--t[a-z-]*|--suffix)$")  # mv options whose value is the next word
RSYNC_VALUE = re.compile(r"^(?:-[A-Za-z]*[eBfTM@]|--(?:exclude|include|exclude-from|include-from|files-from|filter|rsh|rsync-path"
                         r"|backup-dir|suffix|temp-dir|partial-dir|link-dest|copy-dest|compare-dest|log-file|log-file-format"
                         r"|out-format|chmod|chown|usermap|groupmap|bwlimit|max-size|min-size|max-delete|timeout|contimeout|port"
                         r"|address|block-size|modify-window|compress-level|skip-compress|password-file|remote-option|info|debug"
                         r"|iconv|sockopts|stderr|stop-after|stop-at))$")
ROOT = os.path.realpath(os.environ.get("CLAUDE_PROJECT_DIR")
                        or os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
# what deleting is asked about: the assistant itself — its memory, loops, rules, profile, mechanics and tests.
# Temp files, build output, anything outside the folder: no question (examples/ — onboarding asks about it).
CACHE_DIRS = {"__pycache__", ".pytest_cache"}
ASSISTANT = [os.path.join(ROOT, p) for p in
             ("memory", "cos", "CLAUDE.md", "CLAUDE.local.md", "identity.md", "user-profile.md", ".claude", "scripts", "tests")]
SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
KEYWORDS = {"if", "then", "else", "elif", "do", "while", "until", "!", "{", "}", "time", "coproc"}
# wrappers that run another command, and their options that take a value
WRAPPERS = {"sudo": {"-u", "-g", "-h", "-p", "-C"}, "env": {"-u", "-C", "-S"}, "command": set(), "exec": {"-a"},
            "nohup": set(), "nice": {"-n"}, "timeout": {"-s", "-k", "--signal", "--kill-after"},
            "xargs": {"-I", "-J", "-n", "-P", "-L", "-R", "-S", "-s", "-d", "-E", "-a"}, "stdbuf": {"-i", "-o", "-e"}, "caffeinate": set(), "doas": {"-u"}}
SEPARATORS = re.compile(r"^[;&|()]+$")
REDIRECT = re.compile(r"^(>|>>|>\||>&|<&|<>|&>|&>>|<|<<|<<-|<<<)$")
FD_NUMBER = re.compile(r"(?<=\s)\d+(?=[<>])")  # the 2 of `2>/dev/null`: dropped, or it would read as an argument
# find's own ( ) ; reach it escaped or quoted; as marks they are not taken for the shell's operators
ESCAPED = re.compile(r"""(?<=\s)(?:\\([();])|'([();])'|"([();])")(?=\s|$)""")
MARKS = {"(": "\ue000", ")": "\ue001", ";": "\ue002"}
HEREDOC_OPEN = re.compile(r"<<(-?)[ \t]*(\\?)(['\"]?)([^\s'\"<>;&|()]+)\3")


def scan_line(line, q):
    """One line → (line without its comment, the same with quoted text blanked, quote state after it).
    Quote-aware: `# don't …` is a comment, not the start of a quoted string that swallows the next lines."""
    kept, masked, i, n = [], [], 0, len(line)
    while i < n:
        c = line[i]
        if q == "'":
            kept.append(c); masked.append(c if c == "'" else " ")
            q = None if c == "'" else q
        elif q == '"':
            if c == "\\" and i + 1 < n:
                kept.append(line[i:i + 2]); masked.append("  "); i += 2
                continue
            kept.append(c); masked.append(c if c == '"' else " ")
            q = None if c == '"' else q
        elif c == "\\" and i + 1 < n:
            kept.append(line[i:i + 2]); masked.append("  "); i += 2
            continue
        elif c in "'\"":
            q = c
            kept.append(c); masked.append(c)
        elif c == "#" and (i == 0 or line[i - 1] in " \t;&|("):
            break  # a comment runs to the end of the line
        else:
            kept.append(c); masked.append(c)
        i += 1
    return "".join(kept), "".join(masked), q


def split_heredocs(cmd):
    """→ (command text without comments and heredoc bodies, [(opener line, body, delimiter quoted)]).
    A heredoc opener counts only outside quotes and outside $(( )) arithmetic, and `<<<` is a here-string.
    Only the body lines go; the rest of the opener line (`> file && git commit`) stays a command."""
    lines, out, docs, i, q = cmd.split("\n"), [], [], 0, None
    while i < len(lines):
        kept, masked, q = scan_line(lines[i], q)
        out.append(kept)
        i += 1
        for m in re.finditer(r"(?<!<)<<(?!<)", masked):
            before = masked[:m.start()]
            if before.count("((") > before.count("))"):
                continue  # $(( 1 << 4 ))
            h = HEREDOC_OPEN.match(kept, m.start())
            if not h:
                continue
            delim, quoted = h.group(4), bool(h.group(2) or h.group(3))
            body = []
            while i < len(lines) and (lines[i].lstrip("\t") if h.group(1) else lines[i]) != delim:
                body.append(lines[i])
                i += 1
            i += 1  # the delimiter line
            docs.append((kept, "\n".join(body), quoted))
    return "\n".join(out), docs


def tokens(cmd):
    """Quote-aware tokens, with ; & | ( ) < > split off as operator tokens."""
    lex = shlex.shlex(cmd, posix=True, punctuation_chars=";&|()<>")
    lex.whitespace_split = True
    lex.commenters = ""
    try:
        return list(lex)
    except ValueError:  # unbalanced quotes: a rough split is still better than nothing
        return re.findall(r"[;&|()<>]+|[^\s;&|()<>]+", cmd)


def blank_single_quoted(text):
    """Single-quoted text → spaces (nothing runs there). Quote-aware, so the apostrophe in "don't" is not a quote."""
    out, q, i = [], None, 0
    while i < len(text):
        c = text[i]
        if q == "'":
            out.append(c if c in "'\n" else " ")
            q = None if c == "'" else q
        elif c == "\\" and q != "'" and i + 1 < len(text):
            out.append(text[i:i + 2]); i += 2
            continue
        elif q == '"':
            out.append(c)
            q = None if c == '"' else q
        else:
            out.append(c)
            q = c if c in "'\"" else None
        i += 1
    return "".join(out)


def pull_substitutions(text):
    """→ (text with each $(…) and `…` replaced by `$!`, a word of unknown value; [their bodies, innermost first]).
    They run, even inside double quotes; not inside single quotes, where they stay as they are."""
    bodies = []
    while True:  # one pass per level of nesting; the blanked copy has the same length as text
        found = list(re.finditer(r"\$\(([^()]*)\)|(?<!\\)(?:\\\\)*`((?:\\[\s\S]|[^`\\])*)`", blank_single_quoted(text)))
        if not found:
            return text, bodies
        out, at = [], 0
        for m in found:
            bodies.append(text[slice(*m.span(m.lastindex))])
            out += [text[at:m.start()], "$!"]
            at = m.end()
        text = "".join(out) + text[at:]


def segments(cmd):
    """→ (command words, inside a subshell?) for each simple command."""
    seg, depth = [], 0
    cmd = ESCAPED.sub(lambda m: MARKS[m.group(1) or m.group(2) or m.group(3)], FD_NUMBER.sub("", cmd))
    for t in tokens(cmd.replace("\n", " ; ")):
        if SEPARATORS.match(t):
            if seg:
                yield seg, depth > 0
            seg = []
            depth = max(0, depth + t.count("(") - t.count(")"))
        else:
            seg.append(t)
    if seg:
        yield seg, depth > 0


def change_dir(cwd, target):
    """→ the directory after `cd target`, or None when it cannot be known here
    (`cd "$DIR"`, `cd -`, `~user`, a path that does not exist)."""
    if cwd is None or target == "-" or "$" in target or "`" in target or (target.startswith("~") and not target.startswith("~/")):
        return None
    new = os.path.normpath(os.path.join(cwd, os.path.expanduser(target)))
    return new if os.path.isdir(new) else None


def program(seg):
    """→ index of the program word, skipping keywords, VAR=value, `function f` and wrappers with options."""
    i = 0
    while i < len(seg):
        t = seg[i]
        if t == "function":
            i += 2
            continue
        if t in KEYWORDS or re.match(r"^[A-Za-z_]\w*=", t):
            i += 1
            continue
        w = os.path.basename(t)
        if w in WRAPPERS:
            i += 1
            while i < len(seg) and (seg[i].startswith("-") or re.match(r"^\d+(\.\d+)?[smhd]?$", seg[i])):
                i += 2 if seg[i] in WRAPPERS[w] else 1
            continue
        return i
    return None


def git_verdict(args, cwd):
    i = 0
    while i < len(args) and args[i].startswith("-"):
        if args[i] == "-C" and i + 1 < len(args):
            cwd = change_dir(cwd, args[i + 1])
        i += 2 if args[i] in GIT_VALUE_OPTS else 1
    if i >= len(args):
        return None
    sub, rest = args[i], args[i + 1:]
    short = [a for a in rest if re.match(r"^-[A-Za-z]+$", a)]
    if "--help" in rest or rest == ["-h"] or "--dry-run" in rest \
            or (sub in ("clean", "push") and any("n" in a for a in short)):
        return None
    def opt(name):  # a long option, or an abbreviation of it: git accepts any unambiguous prefix
        return any(a == name or (len(a) > 2 and name.startswith(a)) for a in rest)
    force = opt("--force") or any("f" in a for a in short)
    if sub in GIT_ALWAYS:
        return f"git {sub}"
    if sub == "restore":
        staged_only = ("--staged" in rest or "-S" in rest) and not ("--worktree" in rest or "-W" in rest)
        return None if staged_only else "git restore (discards changes)"
    if sub == "rm":
        return None if "--cached" in rest else "git rm (deletes files)"
    if sub == "checkout":
        if any("B" in a for a in short):
            return "git checkout -B (resets a branch)"
        if not force and any(a in ("-b", "--orphan") for a in rest):
            return None  # creating a branch
        paths = [a for a in rest if not a.startswith("-")]
        if force or "--" in rest or "." in rest or len(paths) > 1 or (paths and cwd is None) \
                or any(re.search(r"[*?\[]", p) or p.startswith(":") or os.path.exists(os.path.join(cwd, p)) for p in paths):
            return "git checkout of files (discards changes)"
        return None  # switching branches
    if sub == "switch" and (any("C" in a for a in short) or opt("--force-create")):
        return "git switch -C (resets a branch)"
    if sub == "switch" and (force or opt("--discard-changes")):
        return "git switch --discard-changes"
    if sub == "stash" and rest[:1] and rest[0] in ("drop", "clear"):
        return f"git stash {rest[0]}"
    if sub == "reflog" and rest[:1] and rest[0] in ("expire", "delete"):
        return f"git reflog {rest[0]} (drops recovery points)"
    if sub == "branch" and (force or any(c in a for a in short for c in "DMC")):
        return "git branch, forced (can drop commits)"  # plain -d refuses an unmerged branch
    if sub == "tag" and (force or opt("--delete") or any("d" in a for a in short)):
        return "git tag -d / -f (drops or moves a tag)"
    return None


def fold(path):
    return path.lower() if sys.platform == "darwin" else path  # APFS ignores case by default


def touches_assistant(path, partial=False):
    """True when deleting `path` could remove part of the assistant: it is inside one of its files or folders,
    or contains them (`rm -rf .`, `rm -rf ~/assistant`). partial: `path` is only the literal start of a glob or
    $VAR, so anything it could still grow into counts (`rm -rf mem*` → memory/)."""
    p = os.path.realpath(os.path.normpath(path))  # also through a symlinked folder when the leaf is missing
    if set(p.split(os.sep)) & CACHE_DIRS:
        return False  # __pycache__, .pytest_cache — regenerated by the tools themselves
    p = fold(p)
    under = p if p.endswith(os.sep) else p + os.sep  # "/" stays "/", not "//"
    for a in map(fold, ASSISTANT):
        if p == a or p.startswith(a + os.sep) or a.startswith(under) or (partial and a.startswith(under if path.endswith(os.sep) else p)):
            return True
    return False


def expand_vars(text, cwd):
    """Variables from the hook's environment, except the ones that follow the shell's directory: $PWD is the
    command's cwd (when known), $OLDPWD is left as is (unknown → counted by its literal start). A variable the
    command itself sets stays unknown: a branch, a loop or `read` can change it, and a wrong guess hides a deletion."""
    def one(m):
        name = m.group(1) or m.group(2)
        if name == "PWD":
            return cwd if cwd else m.group(0)
        if name == "OLDPWD":
            return m.group(0)
        return os.environ.get(name, m.group(0))
    return re.sub(r"\$(?:(\w+)|\{(\w+)\})", one, text)


def deletion_targets_assistant(targets, cwd, from_stdin):
    """True when one of the paths — what rm or trash deletes, mv or rsync takes away or cleans, where find starts —
    is the assistant's. A target the guard cannot resolve — a glob,
    $VAR, `…`, ~user, an unknown working directory, names coming from stdin (xargs) — counts by its literal
    start, so `rm /tmp/x*` passes and `rm -rf *` in the assistant's folder asks."""
    if from_stdin and (cwd is None or touches_assistant(cwd)):
        return True
    for t in targets:
        t = expand_vars(t, cwd)  # "$TMPDIR/x", "$CLAUDE_PROJECT_DIR/memory" — known variables resolve
        literal = re.split(r"[$`*?\[{]", t)[0]
        partial = literal != t
        if t.startswith("~") and not t.startswith("~/"):
            literal = ""
        literal = os.path.expanduser(literal)
        if not os.path.isabs(literal):
            if cwd is None:
                return True
            literal = os.path.join(cwd, literal)
        if touches_assistant(literal, partial):
            return True
    return False


def split_args(args, takes_value):
    """→ (positional arguments, [(option, its value when that is the next word)]). `--` ends the options."""
    words, opts, i = [], [], 0
    while i < len(args):
        a = args[i]
        if a == "--":
            return words + args[i + 1:], opts
        if a.startswith("-") and a != "-":
            value = args[i + 1] if takes_value.match(a) and i + 1 < len(args) else None
            opts.append((a, value))
            i += 1 if value is None else 2
        else:
            words.append(a)
            i += 1
    return words, opts


def leaves_folder(dest, sources, cwd):
    """True when a move to `dest` takes the sources out of the assistant's folder, or when that cannot be known
    (`mv memory "$DIR"`). `mv "$f" "${f%.md}.txt"` and `mv {} {}.bak` rename a file beside itself: False."""
    if not dest:
        return True
    if len(sources) == 1 and "/" not in re.sub(r"\$\{\w+//?[^/}]+(?:/[^/}]*)?\}", "", dest):  # ${f/old/new} is no path
        var = re.match(r"^\$(?:(\w+)|\{(\w+)\})$", sources[0])
        if var and re.match(r"^\$\{?" + (var.group(1) or var.group(2)) + r"\b", dest) \
                or sources[0] == "{}" and dest.startswith("{}"):
            return False
    text = expand_vars(dest, cwd)
    literal = re.split(r"[$`*?\[{]", text)[0]
    if not literal or (text.startswith("~") and not re.match(r"^~(/|$)", text)):
        return True
    path = os.path.expanduser(literal)
    if not os.path.isabs(path):
        if cwd is None:  # `cd "$DIR" && mv a b` stays where it was, unless it climbs out
            return ".." in path.split("/") or any(re.match(r"^[/~$`]", s) for s in sources)
        path = os.path.join(cwd, path)
    p, root = fold(os.path.realpath(path)), fold(ROOT)
    if p == root:
        return literal != text and not literal.endswith("/")  # `../assistant$X` may be a sibling
    return not p.startswith(root + os.sep)


def mv_verdict(args, cwd, from_stdin, found_in=None):
    """found_in: the start paths of a `find … -exec mv` — they stand for the `{}` among the sources."""
    words, opts = split_args(args, MV_VALUE)
    dest = None
    for o, value in opts:
        if MV_TARGET.match(o) or (value is not None and o.startswith("--t")):
            dest = value if value is not None else MV_TARGET.match(o).group(1)
            break
    else:
        if len(words) > 1:
            dest = words.pop()
        elif not from_stdin:
            return None  # not a complete command: `mv --help`
    if deletion_targets_assistant(found_in or words, cwd, from_stdin) and leaves_folder(dest, words, cwd):
        return "mv of the assistant's own files (memory, rules, profile or mechanics) out of its folder"
    return None


def rsync_verdict(args, cwd):
    words, opts = split_args(args, RSYNC_VALUE)
    names = [o for o, _ in opts]
    if len(words) < 2 or "--dry-run" in names or "--list-only" in names or any(re.match(r"^-[^-eBfTM@]*n", o) for o in names):
        return None
    def remote(path):
        return re.match(r"^[^/]*:", path)  # host:path, host::module, rsync://…
    sources, dest = [w for w in words[:-1] if not remote(w)], words[-1]
    if any(o == "--del" or o.startswith("--dele") for o in names) and not remote(dest) \
            and deletion_targets_assistant([dest], cwd, False):
        return "rsync --delete into the assistant's own files (memory, rules, profile or mechanics)"
    if any(o.startswith("--remove") for o in names) and deletion_targets_assistant(sources, cwd, False) \
            and (remote(dest) or leaves_folder(dest, sources, cwd)):
        return "rsync that moves the assistant's own files out of its folder"
    return None


def find_verdict(args, cwd, depth):
    starts = []
    for a in args:
        if a.startswith("-") or a in (MARKS["("], "!"):
            break
        starts.append(a)
    starts = starts or ["."]
    runs = []
    for k, a in enumerate(args):
        if a in ("-exec", "-execdir", "-ok", "-okdir") and k + 1 < len(args):
            end = next((j for j in range(k + 1, len(args)) if args[j] == MARKS[";"]), len(args))
            runs.append(args[k + 1:end] or [""])
    if ("-delete" in args or any(os.path.basename(run[0]) in DELETERS for run in runs)) \
            and deletion_targets_assistant(starts, cwd, False):
        return "find that deletes the assistant's own files"
    for run in runs:
        if os.path.basename(run[0]) == "mv":
            v = mv_verdict(run[1:], cwd, False, starts)
        elif os.path.basename(run[0]) in SHELLS and deletion_targets_assistant(starts, cwd, False):
            v = verdict(" ".join(map(shlex.quote, run)), cwd, depth + 1)  # -exec sh -c 'mv "$1" …' _ {}
        else:
            continue
        if v:
            return v
    return None


def verdict(cmd, cwd, depth=0):
    """→ the first reason to ask, or None."""
    if depth > 3:
        return None
    code, docs = split_heredocs(cmd)
    for opener, body, quoted in docs:
        if not quoted:  # an unquoted heredoc expands $(…) in its body
            for inner in pull_substitutions(body)[1]:
                v = verdict(inner, cwd, depth + 1)
                if v:
                    return v
        first = next(segments(opener), ([], False))[0]
        k = program(first)
        if k is not None and os.path.basename(first[k]) in SHELLS \
                and not any(re.match(r"^-[a-z]*c[a-z]*$", a) for a in first[k + 1:]):
            v = verdict(body, cwd, depth + 1)  # `bash <<EOF` runs the body as a script
            if v:
                return v
    code, inners = pull_substitutions(code)
    for inner in inners:
        v = verdict(inner, cwd, depth + 1)
        if v:
            return v
    for seg, in_subshell in segments(code.replace("\\\n", " ")):
        i = program(seg)
        if i is None:
            continue
        prog, args = os.path.basename(seg[i]), [a for a in seg[i + 1:]]
        if prog == "cd":  # `cd sub && git checkout file` — follow it for path checks; unknown → None
            cwd = None if in_subshell else change_dir(cwd, args[0] if args else "~")
            continue
        if prog in ("pushd", "popd"):  # the directory stack is not followed
            cwd = None
            continue
        if prog in SHELLS:
            j = next((k for k, a in enumerate(args) if re.match(r"^-[a-z]*c[a-z]*$", a)), None)
            if j is not None and j + 1 < len(args):
                v = verdict(args[j + 1], cwd, depth + 1)
                if v:
                    return v
            continue
        if prog == "eval":
            v = verdict(" ".join(args), cwd, depth + 1)
            if v:
                return v
            continue
        args = [a for k, a in enumerate(args) if not REDIRECT.match(a) and not (k and REDIRECT.match(args[k - 1]))]
        if prog == "git":
            v = git_verdict(args, cwd)
            if v:
                return v
            continue
        from_stdin = any(os.path.basename(w) == "xargs" for w in seg[:i])
        if prog == "gio" and args[:1] == ["trash"]:
            prog, args = "trash", args[1:]
        v = None
        if prog in DELETERS:
            dd = args.index("--") if "--" in args else len(args)
            targets = [a for a in args[:dd] if not a.startswith("-")] + args[dd + 1:]
            if deletion_targets_assistant(targets, cwd, from_stdin):
                v = f"{prog} of the assistant's own files (memory, rules, profile or mechanics)"
        elif prog == "mv":
            v = mv_verdict(args, cwd, from_stdin)
        elif prog == "rsync":
            v = rsync_verdict(args, cwd)
        elif prog == "find":
            v = find_verdict(args, cwd, depth)
        if v:
            return v
    return None


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return 0
    if not isinstance(data, dict):
        return 0
    inp = data.get("tool_input") if isinstance(data.get("tool_input"), dict) else {}
    cmd = inp.get("command")
    if not isinstance(cmd, str):
        return 0
    why = verdict(cmd, data.get("cwd") or os.getcwd())
    if why:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "ask",
            "permissionDecisionReason": f"{why}: needs the user's explicit yes — this assistant does not commit, push, "
                                        "rewrite history, discard work, delete or move away its own files without asking. Show what it will do and wait.",
        }}))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        if os.environ.get("HARNESS_GUARD_STRICT"):
            raise
        sys.exit(0)
