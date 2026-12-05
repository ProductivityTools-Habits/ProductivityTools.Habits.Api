#!/usr/bin/env python3
"""Small GCS helper used by the Habits backup/restore scripts.

    gcs-backup-tool.py upload   <key_file> <bucket> <object> <src_path>
    gcs-backup-tool.py download <key_file> <bucket> <object> <dest_path>

Uploads/downloads are atomic from the reader's point of view (GCS objects are
replaced atomically; downloads go to <dest>.part and are renamed at the end).
Requires: pip install google-cloud-storage
"""

import os
import sys

from google.cloud import storage


def _client(key_file: str) -> storage.Client:
    return storage.Client.from_service_account_json(key_file)


def upload(key_file: str, bucket_name: str, object_name: str, src_path: str) -> int:
    if not os.path.isfile(src_path) or os.path.getsize(src_path) == 0:
        print(f"ERROR: source file {src_path} is missing or empty.", file=sys.stderr)
        return 1
    blob = _client(key_file).bucket(bucket_name).blob(object_name)
    blob.upload_from_filename(src_path, content_type="application/gzip")
    blob.reload()
    print(
        f"Uploaded {src_path} -> gs://{bucket_name}/{object_name} "
        f"({blob.size} bytes, generation={blob.generation}, updated={blob.updated})"
    )
    return 0


def download(key_file: str, bucket_name: str, object_name: str, dest_path: str) -> int:
    blob = _client(key_file).bucket(bucket_name).blob(object_name)
    if not blob.exists():
        print(f"ERROR: gs://{bucket_name}/{object_name} does not exist.", file=sys.stderr)
        return 1
    blob.reload()
    tmp_path = f"{dest_path}.part"
    blob.download_to_filename(tmp_path)
    os.replace(tmp_path, dest_path)
    print(
        f"Downloaded gs://{bucket_name}/{object_name} "
        f"({blob.size} bytes, updated={blob.updated}) -> {dest_path}"
    )
    return 0


def main() -> int:
    if len(sys.argv) != 6 or sys.argv[1] not in ("upload", "download"):
        print(__doc__, file=sys.stderr)
        return 2
    cmd, key_file, bucket, obj, path = sys.argv[1:6]
    return upload(key_file, bucket, obj, path) if cmd == "upload" else download(key_file, bucket, obj, path)


if __name__ == "__main__":
    sys.exit(main())
