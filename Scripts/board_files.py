"""Read the board from the files the artifact tools save, and prepare writes for them.

`db_list` with `as_file: true` saves a page of documents to one text file: one
JSON object per line, each {id, data, version, updatedAt}. A directory with one
<id>.json per document still works. `db_write_files` takes one file per document.
"""
import glob
import json
import os


def load(paths):
    """The documents in `paths` and their versions, as ({id: data}, {id: version}).

    Each path is a file `db_list` saved, or a directory of <id>.json documents
    (which carry no version).
    """
    docs, versions = {}, {}
    for path in [paths] if isinstance(paths, str) else paths:
        if os.path.isdir(path):
            for f in sorted(glob.glob(os.path.join(path, "*.json"))):
                with open(f) as fh:
                    docs[os.path.splitext(os.path.basename(f))[0]] = json.load(fh)
            continue
        with open(path) as fh:
            for line in fh:
                if not line.startswith("{"):
                    continue
                row = json.loads(line)
                if "id" not in row or not isinstance(row.get("data"), dict):
                    continue
                ref = row["id"].split("/")[-1]
                docs[ref] = row["data"]
                if row.get("version"):
                    versions[ref] = int(row["version"])
    return docs, versions


def important_first(writes):
    """New reports and changes of status, column or flags before changes of text only."""
    return sorted(writes, key=lambda w: w["op"] != "set" and not {"status", "column", "flags"} & set(w["data"]))


def save(writes, out, size):
    """Write one file per document and one batch-NN.json per `size` of them.

    A batch file is the `files` argument of `db_write_files`. Returns how many
    batches there are.
    """
    folder = os.path.join(os.path.abspath(out), "documents")
    os.makedirs(folder, exist_ok=True)
    for old in glob.glob(os.path.join(out, "batch-*.json")) + glob.glob(os.path.join(folder, "*.json")):
        os.remove(old)
    entries = []
    for w in important_first(writes):
        path = os.path.join(folder, w["doc_id"] + ".json")
        with open(path, "w") as fh:
            json.dump(w["data"], fh, separators=(",", ":"))
        entry = {"op": w["op"], "path": "%s/%s" % (w["collection"], w["doc_id"]), "file_path": path}
        if w.get("if_version"):
            entry["ifVersion"] = w["if_version"]
        entries.append(entry)
    batches = [entries[n:n + size] for n in range(0, len(entries), size)]
    for n, batch in enumerate(batches, 1):
        with open(os.path.join(out, "batch-%02d.json" % n), "w") as fh:
            json.dump({"files": batch}, fh, separators=(",", ":"))
    return len(batches)
