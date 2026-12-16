# AI Cost Analytics

Where is the AI API budget going, and how can it be reduced? An end-to-end analysis of 150,000 API requests using **PostgreSQL, Python (pandas, matplotlib) and Power BI**.

## Dashboard Preview

### 1. Executive Overview
![Overview](1_ai cost dashboad-1.png)

### 2. Model Cost & Token Analysis
![Models](2_ai cost dashboad-2.png)

### 3. Department Budget & Spend
![Departments](3_ai cost dashboad-3.png)

### 4. Smart Routing Cost Savings
![Savings](4_ai cost dashboad-4.png)

### 5. API Reliability & Error Tracking
![Reliability](5_ai cost dashboad-5.png)

## Business Problem

A company's AI API bill is far larger than its traffic suggests, and almost all of it comes from one model. The goal was to find where the money goes, why, and what to do about it.

## Dataset

- 3 tables: `fact_logs` (request logs), `dim_users`, `dim_models`
- 150,000 requests, 200 users, 5 departments, 5 models
- Period: 4 Aug to 2 Nov 2026 (about 3 months)
- Source: [add the dataset source here, for example Kaggle link or "synthetic practice dataset"]

Cost is calculated per request as `prompt_tokens / 1000 * input_rate + completion_tokens / 1000 * output_rate`. Only successful requests (HTTP 200) are treated as billed.

## Key Findings

| Finding | Result |
|---|---|
| Total spend | **$2,898** |
| Share of bill from `claude-3-opus` | **79.5%** ($2,303) from only 20% of requests |
| Opus + `gpt-4o` together | 98.4% of the bill |
| Other 3 models combined | $46.51 (1.6%) |
| Department spend | Evenly spread, 17.9% to 22.0% each |
| Failed requests | 10.0% (8.0% rate limit 429, 2.0% server error 500) |
| Budget vs actual | No user exceeded budget in any complete month |

**Why it happens**
1. Opus is priced far higher: about $0.077 per request versus $0.018 for gpt-4o and $0.0005 for haiku, with the same share of traffic.
2. Premium models receive longer requests (about 2.4x more prompt tokens than haiku and gpt-3.5-turbo).
3. The pattern is the same in every department (opus is about 79.5% of each bill), which suggests no model routing policy is in place.

## Recommendation: Task-Based Model Routing

| Request size | Suggested model |
|---|---|
| Small (under 500 tokens) | claude-3-haiku or gpt-3.5-turbo |
| Medium (500 to 2,000 tokens) | gpt-4o |
| Long and complex (2,000+ tokens) | claude-3-opus |

| Option | What changes | Potential saving | Share of total bill |
|---|---|---|---|
| A | Small requests to haiku | ~$220 | ~7.6% |
| **B (recommended)** | Small to haiku, medium to gpt-4o, long stays on opus | **~$1,045** | **~36%** |
| C | All opus traffic to gpt-4o | ~$1,745 | ~60% |

Start with a 2 to 4 week pilot on about 10% of opus traffic and track response quality and error rate before rolling out.

## Dashboard

A 5-page Power BI dashboard (Overview, Models, Departments, Savings, Reliability).

![Savings page](images/dashboard_savings.png)

## Tools

PostgreSQL, SQL (window functions, CTEs, views), Python (pandas, matplotlib, SQLAlchemy), Jupyter Notebook, Power BI (DAX)

## Repository Structure

```
ai-cost-analytics/
├── README.md
├── sql/
│   └── ai_cost_analytics.sql
├── notebooks/
│   ├── 01_data_validation.ipynb
│   └── 02_analysis_and_charts.ipynb
└── images/
```

## How to Reproduce

1. Load the three tables into PostgreSQL and run `sql/ai_cost_analytics.sql`.
2. Run `notebooks/01_data_validation.ipynb` to check nulls, duplicates, invalid values and referential integrity.
3. Run `notebooks/02_analysis_and_charts.ipynb` for the analysis and charts.

The raw data is not included in this repository.

## Limitations

- Savings are **potential, not guaranteed**. The simulation assumes the cheaper model gives acceptable quality and uses the same token counts.
- Prompt size is only a proxy for task difficulty, since a short prompt can still be a hard task.
- Failed requests (429 and 500) are counted as zero cost. This should be confirmed with the provider.
- The data covers about 3 months, and August and November are partial months, so daily averages were used for trends.
- The `endpoint_type` column does not match the models (chat models appear on the embeddings endpoint), so no conclusions were drawn from it.
- The dataset appears to be simulated, so real-world results may differ.
