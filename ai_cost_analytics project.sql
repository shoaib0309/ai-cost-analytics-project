CREATE DATABASE ai_cost_analytics;

SELECT * FROM dim_models;
SELECT * FROM dim_users;
SELECT * FROM encoding_practice_dataset;
SELECT * FROM fact_logs;


-- -----Check Referential Integrity---------
-- check fake entry in dim_users
SELECT COUNT(*) AS total_user_logs
FROM fact_logs f
LEFT JOIN dim_users du ON f.user_id = du.user_id
WHERE du.user_id IS NULL;


-- check fake entry in dim_model
SELECT COUNT(*) AS total_model_logs
FROM fact_logs f
LEFT JOIN dim_models dm ON dm.model_id = f.model_id
WHERE dm.model_id IS NULL;


-- -------Set primary keys ------------
ALTER TABLE dim_models ADD PRIMARY KEY (Model_id);
ALTER TABLE dim_users ADD PRIMARY KEY (user_id);


-- ------Convert timestamp column text into timestamp--------
ALTER TABLE fact_logs ALTER COLUMN timestamp TYPE TIMESTAMP USING timestamp::TIMESTAMP; 


-- ------convert input and out columns double precision into numeric------
ALTER TABLE dim_models
ALTER COLUMN input_rate_per_1k TYPE NUMERIC (10, 6),
ALTER COLUMN output_rate_per_1k TYPE NUMERIC (10, 6);


-- Convert user_id & model_id into foreign key--------
ALTER TABLE fact_logs
Add CONSTRAINT fk_user FOREIGN KEY (user_id) REFERENCES dim_users(user_id);

ALTER TABLE fact_logs
ADD CONSTRAINT fk_model FOREIGN KEY (model_id) REFERENCES dim_models(model_id);


-- create index of user_id, model_id and timestap columns in fact_logs table for fast query
CREATE INDEX idx_logs_timestamp ON fact_logs(timestamp);
CREATE INDEX idx_logs_user_id ON fact_logs(user_id);
CREATE INDEX idx_logs_model_id ON fact_logs(model_id);


-- ----Create dataset of dim_models, dim_users and fact_logs----
SELECT 
    f."timestamp",
	f.user_id,
	f.model_id,
	f.endpoint_type,
	f.prompt_tokens,
	f.completion_tokens,
	f.latency_seconds,
	f.http_status_code,
	f.ip_address,
	f.session_id,

	u.department,
	u.tier,
	u.region,
	u.monthly_budget_usd,

	m.model_name,
	m.provider,
	m.input_rate_per_1k,
	m.output_rate_per_1k

From fact_logs f
INNER JOIN dim_users u ON f.user_id = u.user_id
INNER JOIN dim_models m ON f.model_id = m.model_id;


-- ---- find exact cost in usd----------
CREATE OR REPLACE VIEW vw_master_api_logs AS 
SELECT
     f."timestamp",
	 f.user_id,
	 f.model_id,
	 f.prompt_tokens,
	 f.completion_tokens,
	 f.http_status_code,
	 f.ip_address,

	 u.department,
	 u.tier,
	 u.region,
	 u.monthly_budget_usd,

	 m.model_name,
	 m.provider,
	 m.input_rate_per_1k,
	 m.output_rate_per_1k,

	 CASE WHEN f.http_status_code = 200 THEN
	 ROUND(
         ((f.prompt_tokens / 1000.0) * input_rate_per_1k)+
		 ((f.completion_tokens / 1000.0) * output_rate_per_1k), 6
	     )
	 ELSE 0.00 END AS exact_cost_usd

	 FROM fact_logs f
	 INNER JOIN dim_users u ON f.user_id = u.user_id
	 INNER JOIN dim_models m ON f.model_id = m.model_id;

	 SELECT * FROM vw_master_api_logs;



 -- -----total bill of all departments-----------
SELECT 
    department,
    COUNT(*) AS total_requests,
    ROUND(SUM(exact_cost_usd), 2) AS total_bill_usd
FROM vw_master_api_logs
GROUP BY department
ORDER BY total_bill_usd DESC;



-- ---------Time Series analysis--------
-- Month_over_Month(MOM) cost growth
WITH monthly_costs AS(
SELECT 
    DATE_TRUNC('month', timestamp)::DATE AS billing_month,
	COUNT(*) AS total_requests,
	ROUND(SUM(exact_cost_usd), 2) AS current_month_cost
FROM vw_master_api_logs
GROUP BY DATE_TRUNC('month', timestamp)	
)
 SELECT
     billing_month,
	 total_requests,
	 current_month_cost,
	 LAG(current_month_cost) OVER (ORDER BY billing_month) AS previous_month_cost,
	 ROUND(
        ((current_month_cost - LAG(current_month_cost) OVER (ORDER BY billing_month))
		/ NULLIF(LAG(current_month_cost) OVER (ORDER BY billing_month), 0))* 100, 2
	 ) AS mom_growth_percent
 FROM monthly_costs
 ORDER BY billing_month;

 -- Peak hours of errors-------
SELECT
    EXTRACT(HOUR FROM timestamp) AS hour_of_day,
    COUNT(*) AS total_hits,
    COUNT(CASE WHEN http_status_code = 429 THEN 1 END) AS errors_429,
    COUNT(CASE WHEN http_status_code >= 400 THEN 1 END) AS all_errors,
    ROUND(COUNT(CASE WHEN http_status_code >= 400 THEN 1 END) * 100.0 / COUNT(*), 2) AS error_rate_pct
FROM vw_master_api_logs
GROUP BY EXTRACT(HOUR FROM timestamp)
ORDER BY error_rate_pct DESC;


-- find model wise cost--------
SELECT
    provider,
    model_name,
    COUNT(*) AS requests,
    ROUND(SUM(exact_cost_usd), 2) AS total_cost_usd,
    ROUND(AVG(exact_cost_usd), 6) AS avg_cost_per_request
FROM vw_master_api_logs
GROUP BY provider, model_name
ORDER BY total_cost_usd DESC;


-- Top 10 spenders------------
SELECT
    user_id,
    department,
    ROUND(SUM(exact_cost_usd), 2) AS total_cost_usd,
    COUNT(*) AS requests
FROM vw_master_api_logs
GROUP BY user_id, department
ORDER BY total_cost_usd DESC
LIMIT 10;


-- find Budget vs Actual------------
WITH user_month AS (
    SELECT
        user_id,
        department,
        DATE_TRUNC('month', timestamp)::DATE AS billing_month,
        MAX(monthly_budget_usd) AS monthly_budget_usd,
        SUM(exact_cost_usd) AS actual_cost_usd
    FROM vw_master_api_logs
    GROUP BY user_id, department, DATE_TRUNC('month', timestamp)
)
SELECT
    user_id,
    department,
    billing_month,
    monthly_budget_usd,
    ROUND(actual_cost_usd, 2) AS actual_cost_usd,
    ROUND(actual_cost_usd / NULLIF(monthly_budget_usd, 0) * 100, 1) AS budget_used_pct,
    CASE WHEN actual_cost_usd > monthly_budget_usd THEN 'OVER BUDGET' ELSE 'OK' END AS status
FROM user_month
ORDER BY budget_used_pct DESC;


-- 1. Model aur endpoint ka taluq
SELECT m.model_name, f.endpoint_type,
       COUNT(*) AS requests,
       ROUND(AVG(f.prompt_tokens)) AS avg_prompt_tokens,
       ROUND(AVG(f.completion_tokens)) AS avg_completion_tokens
FROM fact_logs f
JOIN dim_models m ON f.model_id = m.model_id
GROUP BY m.model_name, f.endpoint_type
ORDER BY m.model_name, requests DESC;


-- 2. Department aur model ka mix (kya har department mein barabar hai?)
SELECT department, model_name,
       ROUND(SUM(exact_cost_usd), 2) AS cost_usd
FROM vw_master_api_logs
GROUP BY department, model_name
ORDER BY department, cost_usd DESC;