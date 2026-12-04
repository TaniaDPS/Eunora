"""Offline BE-6 entry point. JSON input only; never deserialize a supplied model."""

import argparse
import json
from pathlib import Path

from app.ml.candidate import CandidateDataError
from app.ml.offline import load_acceptance_bundle, train_bundle
from app.ml.training import TrainingDataError


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate/train an offline acceptance candidate.")
    parser.add_argument("--bundle", type=Path, required=True)
    parser.add_argument(
        "--manifest-sha256", required=True, help="Hash from a trusted export channel"
    )
    parser.add_argument("--privacy-review", type=Path, required=True)
    parser.add_argument("--privacy-review-sha256", required=True)
    parser.add_argument("--data-origin", choices=["verified_real", "synthetic"], required=True)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--validate-only", action="store_true")
    args = parser.parse_args()
    if not args.validate_only and args.output is None:
        parser.error("--output is required for training")
    kwargs = dict(
        manifest_sha256=args.manifest_sha256,
        privacy_review=args.privacy_review,
        privacy_review_sha256=args.privacy_review_sha256,
        data_origin=args.data_origin,
    )
    try:
        if args.validate_only:
            from app.ml.acceptance_training import prepare_acceptance
            from app.ml.training import DEFAULT_TRAINING_CONFIG

            rows, _, _, _ = load_acceptance_bundle(args.bundle, **kwargs)
            prepare_acceptance(rows, DEFAULT_TRAINING_CONFIG)
            print(json.dumps({"status": "technically_valid", "artifact_generated": False}))
        else:
            result = train_bundle(args.bundle, args.output, **kwargs)
            print(json.dumps(result, sort_keys=True))
    except (TrainingDataError, CandidateDataError) as error:
        print(
            json.dumps(
                {"status": "rejected", "artifact_generated": False, "diagnostic": str(error)}
            )
        )
        return 2
    except Exception:
        print(
            json.dumps(
                {
                    "status": "failed",
                    "artifact_generated": False,
                    "diagnostic": "Offline training failed; no input contents logged.",
                }
            )
        )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
