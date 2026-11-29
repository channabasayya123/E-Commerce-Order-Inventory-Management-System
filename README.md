# E-Commerce Order & Inventory Management System

**Database:** MySQL 8.0+  
**Type:** SQL database project  
**Main file:** `ecommerce_management.sql`

## What the project does

This project models the database layer of an online store. It stores customers, categories, suppliers, products, stock, orders, order items, and payments. It includes sample data, reporting views, a stored procedure, and triggers that keep inventory in sync with order-item changes and order cancellation.

## Requirements

- MySQL Server 8.0 or later
- MySQL Workbench (recommended) or the MySQL command-line client

## How to run

1. Open MySQL Workbench and connect to your local MySQL Server.
2. Open `ecommerce_management.sql`.
3. Execute the full script.
4. Refresh the Schemas panel and select `ecommerce_management`.
5. Run the report queries near the end of the SQL file by removing the leading `--` from the query you want to execute. Run each report separately.

The script drops and recreates the project tables and objects. **Do not run it against a database containing data you need to keep.**

## Database relationships

- One customer can place many orders.
- One category can contain many products.
- One supplier can supply many products.
- One product has one inventory record.
- One order can contain many order items.
- One product can appear in many order items.
- One order can have payment records.

`order_items` is the junction table that resolves the many-to-many relationship between orders and products. It stores the unit price at the time of purchase, so later product price changes do not rewrite historical order totals.

## Important internal behaviour

- `line_total` is a stored generated column: MySQL calculates `quantity * unit_price` when an order item is inserted or updated.
- Before an order item is inserted, a trigger checks that the order is not cancelled and enough stock exists.
- After insertion, a trigger deducts the ordered quantity from inventory.
- When an item quantity is increased or decreased, triggers validate and adjust the stock difference.
- When an item is deleted from a non-cancelled order, its quantity is returned to stock.
- When an order changes to `CANCELLED`, a trigger returns all its item quantities to stock once.
- Views package frequently used reporting joins. The stored procedure returns a selected customer's order summary.

## Resume entry (use after you run and understand the project)

**E-Commerce Order & Inventory Management System | MySQL**

- Designed a normalized relational database for customers, products, suppliers, orders, payments, and inventory.
- Implemented primary/foreign-key relationships, constraints, joins, subqueries, CTEs, and window-function reporting queries.
- Developed views and a stored procedure for reusable order and sales reports.
- Implemented triggers to validate stock availability and automatically update inventory during order-item changes and order cancellation.

Only list the concepts you have personally run and can explain in an interview.

## Scope note

This is a database project, not a complete shopping website. It does not include a frontend, login system, shipping integration, or a live payment gateway. Payment rows are sample records for database practice.
