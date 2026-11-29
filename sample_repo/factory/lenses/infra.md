- Region ap-southeast-1 for everything; resource names `countdown-notes-<env>-<name>`.
- The table: on-demand, point-in-time recovery on, `RemovalPolicy.RETAIN` and
  deletion protection in prod.
- Each Lambda has its own role with only the DynamoDB actions it uses on this table:
  `countdown-api` needs GetItem, PutItem, Query, BatchWriteItem;
  `notes-api` needs GetItem, PutItem, DeleteItem, Query. No `*` actions or
  resources.
- Lambdas: Python 3.12, arm64, 256 MB, 10 s timeout, log retention 30 days.
- The web bucket is private and versioned; only Amplify deploys from it.
- API stage throttling stays at 20 requests a second steady, 50 burst, unless the
  design changes it.
- `cdk synth -c env=dev` must work without AWS credentials for lookups.
