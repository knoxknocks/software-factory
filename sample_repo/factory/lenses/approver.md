Escalate when the change:

- changes how the caller's identity is read, the JWT authorizer, token lifetimes or
  CORS origins;
- changes the DynamoDB key design (`pk`, `sk` formats) or deletes or renames an
  attribute existing items have;
- widens an IAM role, makes any resource public, or adds an AWS service;
- changes what happens to data on account deletion (NFR-6);
- logs anything that could contain note text or an email address.
