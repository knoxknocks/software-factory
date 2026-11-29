# Requirements: <project name>

What the system must do. You write this file; the architect designs from it
(`/architect`) and never changes it. Number every item so designs, plans and
issues can refer to it. Replace every `<...>` and delete what doesn't apply.

## Problem and goals

What is wrong or missing today, and what success looks like, with numbers where
you have them ("90% of receipts processed without manual review").

## Users and outside systems

- <user type>: <what they do>
- <outside system>: <what it does, and whether it calls us or we call it>

## Use cases

- U1: <who> <does what> and <sees what result>, within <time>.
- U2: ...

## Functional requirements

- F1: <a rule the system must follow>
- F2: ...

## Non-functional requirements

These decide most of the architecture; give numbers.

- NFR-1 Volume: <normal and peak requests per second, records per day, data size>
- NFR-2 Latency: <how fast each use case must respond>
- NFR-3 Availability: <uptime target; what may be down and for how long>
- NFR-4 Security: <who may see what; personal data; encryption; audit>
- NFR-5 Compliance and residency: <laws, regions data must stay in>
- NFR-6 Retention: <how long each kind of data is kept, and deletion>
- NFR-7 Cost: <monthly ceiling, or what must scale to zero>

## Constraints

- <cloud, region, languages, existing systems that must be reused, deadlines>

## Out of scope

- <what not to build>

## Open questions

- <what you don't know yet; the architect proposes an answer to each>
