"""Generate reproducible synthetic transaction NDJSON; no Snowflake writes."""
import argparse
import calendar
import copy
import json
import random
import subprocess
from collections import Counter
from datetime import date, datetime, timedelta
from pathlib import Path

START = date(2025, 12, 1)
END = date(2026, 11, 30)
WEIGHTS = [170, 70, 75, 85, 80, 90, 95, 85, 90, 100, 110, 150]
CATEGORIES = ['Electronics', 'Fashion', 'Home', 'Accessories', 'Beauty', 'Sports']


def fetch_customers():
    # Read only the identifiers and registration dates needed for generation.
    query = '''SELECT customer_id, TO_CHAR(created_at::DATE, 'YYYY-MM-DD') AS created_date
    FROM DBT_PRACTICE.DEV.DIM_CUSTOMER_INCREMENTAL ORDER BY customer_id'''
    result = subprocess.run(['snow', 'sql', '-c', 'dbt_practice', '-q', query,
                             '--format', 'JSON'], capture_output=True, text=True, check=True)
    rows = json.loads(result.stdout)
    return [{k.lower(): v for k, v in row.items()} for row in rows]


def generate(rows, output):
    rng = random.Random(42)
    # Reject missing or duplicate keys rather than silently inventing customers.
    ids = [r['customer_id'] for r in rows]
    if not ids or None in ids or len(set(ids)) != len(ids):
        raise ValueError('Customer key integrity failed')
    customers = [(r['customer_id'], date.fromisoformat(r['created_date'])) for r in rows]
    customers = sorted((c for c in customers if c[1] <= END), key=lambda c: str(c[0]))
    rng.shuffle(customers)
    # Assign persistent purchasing propensities, including non-buyers.
    profiles = [(cid, registered, 8 if i < len(customers)*.15 else
                 3 if i < len(customers)*.60 else 1 if i < len(customers)*.90 else 0)
                for i, (cid, registered) in enumerate(customers)]
    months = [(2025, 12)] + [(2026, m) for m in range(1, 12)]
    days = [date(y,m,d) for y,m in months for d in range(1,calendar.monthrange(y,m)[1]+1)]
    # Exclude dates with no eligible buyers; never create pre-registration orders.
    pools = {d: [(cid,w) for cid,registered,w in profiles if registered <= d and w] for d in days}
    days = [d for d in days if pools[d]]
    if not days:
        raise ValueError('No eligible purchasing customers in historical window')
    day_weights = [WEIGHTS[months.index((d.year,d.month))] / calendar.monthrange(d.year,d.month)[1] for d in days]
    batches = {f'{y}_{m:02}': [] for y,m in months}
    records = []

    def make_order(number, day):
        # Select a registered customer using the assigned purchase propensity.
        pool = pools[day]
        cid = rng.choices([p[0] for p in pool], weights=[p[1] for p in pool])[0]
        stamp = datetime.combine(day, datetime.min.time()) + timedelta(seconds=rng.randrange(86400))
        items = []
        total_cents = 0
        for line in range(1, rng.randint(1,5)+1):
            product = rng.randint(1,60)
            cents = 500 + product*175
            quantity = rng.randint(1,3)
            total_cents += cents*quantity
            items.append(dict(line_id=line, product_id=f'P{product:03}', category=CATEGORIES[(product-1)//10], quantity=quantity, unit_price=cents/100))
        return dict(transaction_id=f'TXN{number:07}', customer_id=cid, transaction_date=stamp.isoformat(),
                    status=rng.choices(['completed','failed','cancelled'],[90,6,4])[0],
                    payment=dict(method=rng.choice(['card','bank_transfer','wallet']),currency='USD',amount=total_cents/100),
                    items=items, metadata=dict(channel=rng.choice(['web','mobile_app','store','marketplace']),
                    device=rng.choice(['android','ios','desktop']),updated_at=(stamp+timedelta(minutes=5)).isoformat()))

    for number, day in enumerate(rng.choices(days, weights=day_weights, k=20000),1):
        order = make_order(number,day)
        records.append(order)
        batches[f'{day.year}_{day.month:02}'].append(order)

    # Keep simulation batches separate from the clean historical baseline.
    simulations = {}
    simulations['incremental_batch'] = [make_order(i, days[-1]) for i in range(20001,20201)]
    simulations['updated_transactions'] = copy.deepcopy(records[:50])
    for order in simulations['updated_transactions']:
        order['status'] = 'completed' if order['status'] != 'completed' else 'cancelled'
        order['metadata']['updated_at'] = '2026-12-02T12:00:00'
        order['metadata']['schema_version'] = 2
    simulations['late_arriving_transactions'] = [make_order(i, days[0]) for i in range(20201,20231)]
    for order in simulations['late_arriving_transactions']:
        order['metadata']['updated_at'] = '2026-12-02T13:00:00'
    simulations['duplicate_transactions'] = copy.deepcopy(records[50:90])
    invalid = [make_order(i, days[-1]) for i in range(20231,20301)]
    unknown = '__UNKNOWN_CUSTOMER__'
    if unknown in ids:
        raise ValueError('Unknown-customer sentinel conflicts with source')
    # Each group has exactly ten records and one deliberately injected defect.
    for i, order in enumerate(invalid):
        group = i//10
        if group == 0: order['customer_id'] = None
        elif group == 1: order['customer_id'] = unknown
        elif group == 2: order['payment']['amount'] = 'invalid'
        elif group == 3: del order['payment']['method']
        elif group == 4: order['items'] = []
        else: order['payment']['amount'] += 10
    simulations['invalid_transactions'] = invalid
    casing = [make_order(i, days[-1]) for i in range(20301,20321)]
    for order in casing: order['status'] = '  ' + order['status'].upper() + '  '
    simulations['status_normalization'] = casing

    # Refuse to overwrite existing source files or mix separate generation runs.
    output.mkdir(parents=True, exist_ok=False)
    manifest = {'seed':42,'source_customers':len(ids),'eligible_customers':len(customers),
                'base_transactions':len(records),'base_unique_transactions':len({r['transaction_id'] for r in records}),
                'base_purchasing_customers':len({r['customer_id'] for r in records}),
                'base_item_rows':sum(len(r['items']) for r in records),
                'base_completed_revenue_usd':sum(round(r['payment']['amount']*100) for r in records if r['status']=='completed')/100,
                'base_status_counts':dict(Counter(r['status'] for r in records)),
                'invalid_groups':dict.fromkeys(['missing_customer','unknown_customer','invalid_amount','missing_method','empty_items','amount_mismatch'],10),
                'files':{}}
    def write_batch(folder, name, orders):
        path = output / folder / (name+'.json')
        path.parent.mkdir(exist_ok=True)
        with path.open('w',encoding='utf-8') as f:
            for order in orders: f.write(json.dumps(order,allow_nan=False)+'\n')
        # Re-read each line to verify serialization and physical row count.
        with path.open(encoding='utf-8') as f: count = sum(1 for line in f if isinstance(json.loads(line),dict))
        assert count == len(orders)
        manifest['files'][str(path.relative_to(output))] = count
    for month, orders in batches.items(): write_batch('transactions','transactions_'+month,orders)
    for name, orders in simulations.items(): write_batch('simulation',name,orders)
    assert manifest['base_unique_transactions'] == 20000
    manifest['total_json_records'] = sum(manifest['files'].values())
    (output/'generation_manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print(json.dumps(manifest,indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,default=Path('data/transaction_generation_v2'))
    args = parser.parse_args()
    generate(fetch_customers(),args.output)
