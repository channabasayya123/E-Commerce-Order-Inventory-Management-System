-- E-Commerce Order & Inventory Management System
-- Target: MySQL 8.0+
-- Run this entire script in MySQL Workbench or the mysql command-line client.

CREATE DATABASE IF NOT EXISTS ecommerce_management;
USE ecommerce_management;

-- Drop objects in dependency-safe order so the script can be rerun.
DROP VIEW IF EXISTS vw_order_summary;
DROP VIEW IF EXISTS vw_product_sales;
DROP PROCEDURE IF EXISTS sp_customer_order_summary;
DROP TABLE IF EXISTS payments;
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS inventory;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS suppliers;
DROP TABLE IF EXISTS categories;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customer_id INT AUTO_INCREMENT PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    email VARCHAR(150) NOT NULL UNIQUE,
    phone VARCHAR(20),
    city VARCHAR(80) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE categories (
    category_id INT AUTO_INCREMENT PRIMARY KEY,
    category_name VARCHAR(80) NOT NULL UNIQUE,
    description VARCHAR(255)
) ENGINE=InnoDB;

CREATE TABLE suppliers (
    supplier_id INT AUTO_INCREMENT PRIMARY KEY,
    supplier_name VARCHAR(120) NOT NULL,
    email VARCHAR(150) UNIQUE,
    city VARCHAR(80) NOT NULL
) ENGINE=InnoDB;

CREATE TABLE products (
    product_id INT AUTO_INCREMENT PRIMARY KEY,
    product_name VARCHAR(120) NOT NULL,
    category_id INT NOT NULL,
    supplier_id INT NOT NULL,
    unit_price DECIMAL(10,2) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT chk_product_price CHECK (unit_price >= 0),
    CONSTRAINT fk_products_category FOREIGN KEY (category_id)
        REFERENCES categories(category_id),
    CONSTRAINT fk_products_supplier FOREIGN KEY (supplier_id)
        REFERENCES suppliers(supplier_id)
) ENGINE=InnoDB;

CREATE TABLE inventory (
    product_id INT PRIMARY KEY,
    quantity_in_stock INT NOT NULL DEFAULT 0,
    reorder_level INT NOT NULL DEFAULT 5,
    last_updated TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT chk_inventory_quantity CHECK (quantity_in_stock >= 0),
    CONSTRAINT chk_reorder_level CHECK (reorder_level >= 0),
    CONSTRAINT fk_inventory_product FOREIGN KEY (product_id)
        REFERENCES products(product_id)
) ENGINE=InnoDB;

CREATE TABLE orders (
    order_id INT AUTO_INCREMENT PRIMARY KEY,
    customer_id INT NOT NULL,
    order_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status ENUM('PLACED','PROCESSING','SHIPPED','DELIVERED','CANCELLED')
        NOT NULL DEFAULT 'PLACED',
    CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id)
        REFERENCES customers(customer_id)
) ENGINE=InnoDB;

CREATE TABLE order_items (
    order_item_id INT AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    product_id INT NOT NULL,
    quantity INT NOT NULL,
    unit_price DECIMAL(10,2) NOT NULL,
    line_total DECIMAL(12,2) GENERATED ALWAYS AS (quantity * unit_price) STORED,
    CONSTRAINT chk_order_item_quantity CHECK (quantity > 0),
    CONSTRAINT chk_order_item_price CHECK (unit_price >= 0),
    CONSTRAINT uq_order_product UNIQUE (order_id, product_id),
    CONSTRAINT fk_order_items_order FOREIGN KEY (order_id)
        REFERENCES orders(order_id) ON DELETE CASCADE,
    CONSTRAINT fk_order_items_product FOREIGN KEY (product_id)
        REFERENCES products(product_id)
) ENGINE=InnoDB;

CREATE TABLE payments (
    payment_id INT AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    payment_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    amount DECIMAL(12,2) NOT NULL,
    payment_method ENUM('UPI','CARD','NET_BANKING','COD') NOT NULL,
    payment_status ENUM('PENDING','SUCCESS','FAILED','REFUNDED') NOT NULL DEFAULT 'PENDING',
    transaction_reference VARCHAR(100) UNIQUE,
    CONSTRAINT chk_payment_amount CHECK (amount >= 0),
    CONSTRAINT fk_payments_order FOREIGN KEY (order_id)
        REFERENCES orders(order_id)
) ENGINE=InnoDB;

-- Triggers: maintain stock automatically when order items are inserted,
-- updated, deleted, or when an order is cancelled.
DELIMITER $$

CREATE TRIGGER trg_order_items_before_insert
BEFORE INSERT ON order_items
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;
    DECLARE v_order_status VARCHAR(20);

    SELECT status INTO v_order_status
    FROM orders WHERE order_id = NEW.order_id;

    IF v_order_status = 'CANCELLED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot add items to a cancelled order';
    END IF;

    SELECT quantity_in_stock INTO v_stock
    FROM inventory WHERE product_id = NEW.product_id
    FOR UPDATE;

    IF v_stock IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Inventory record does not exist for this product';
    ELSEIF v_stock < NEW.quantity THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Insufficient stock for this order';
    END IF;
END$$

CREATE TRIGGER trg_order_items_after_insert
AFTER INSERT ON order_items
FOR EACH ROW
BEGIN
    UPDATE inventory
    SET quantity_in_stock = quantity_in_stock - NEW.quantity
    WHERE product_id = NEW.product_id;
END$$

CREATE TRIGGER trg_order_items_before_update
BEFORE UPDATE ON order_items
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;
    DECLARE v_order_status VARCHAR(20);

    SELECT status INTO v_order_status
    FROM orders WHERE order_id = OLD.order_id;

    IF v_order_status = 'CANCELLED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot modify items in a cancelled order';
    END IF;

    IF NEW.product_id <> OLD.product_id OR NEW.order_id <> OLD.order_id THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Changing the order or product on an item is not supported';
    END IF;

    IF NEW.quantity > OLD.quantity THEN
        SELECT quantity_in_stock INTO v_stock
        FROM inventory WHERE product_id = NEW.product_id
        FOR UPDATE;
        IF v_stock < (NEW.quantity - OLD.quantity) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Insufficient stock for the increased quantity';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_order_items_after_update
AFTER UPDATE ON order_items
FOR EACH ROW
BEGIN
    UPDATE inventory
    SET quantity_in_stock = quantity_in_stock + OLD.quantity - NEW.quantity
    WHERE product_id = NEW.product_id;
END$$

CREATE TRIGGER trg_order_items_before_delete
BEFORE DELETE ON order_items
FOR EACH ROW
BEGIN
    DECLARE v_order_status VARCHAR(20);
    SELECT status INTO v_order_status
    FROM orders WHERE order_id = OLD.order_id;

    IF v_order_status <> 'CANCELLED' THEN
        UPDATE inventory
        SET quantity_in_stock = quantity_in_stock + OLD.quantity
        WHERE product_id = OLD.product_id;
    END IF;
END$$

CREATE TRIGGER trg_orders_before_update
BEFORE UPDATE ON orders
FOR EACH ROW
BEGIN
    IF OLD.status = 'CANCELLED' AND NEW.status <> 'CANCELLED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'A cancelled order cannot be reopened';
    END IF;
END$$

CREATE TRIGGER trg_orders_after_cancel
AFTER UPDATE ON orders
FOR EACH ROW
BEGIN
    IF OLD.status <> 'CANCELLED' AND NEW.status = 'CANCELLED' THEN
        UPDATE inventory i
        JOIN order_items oi ON oi.product_id = i.product_id
        SET i.quantity_in_stock = i.quantity_in_stock + oi.quantity
        WHERE oi.order_id = NEW.order_id;
    END IF;
END$$

DELIMITER ;

-- Sample data. IDs are generated in insertion order after a fresh run.
INSERT INTO customers (full_name, email, phone, city) VALUES
('Aarav Sharma','aarav@example.com','9876500001','Bengaluru'),
('Diya Patil','diya@example.com','9876500002','Pune'),
('Rohan Kulkarni','rohan@example.com','9876500003','Hyderabad'),
('Meera Rao','meera@example.com','9876500004','Bengaluru'),
('Kabir Shah','kabir@example.com','9876500005','Chennai'),
('Ananya Das','ananya@example.com','9876500006','Mysuru');

INSERT INTO categories (category_name, description) VALUES
('Electronics','Electronic devices and accessories'),
('Books','Printed learning and entertainment books'),
('Home','Useful products for the home'),
('Accessories','Everyday personal and computer accessories');

INSERT INTO suppliers (supplier_name, email, city) VALUES
('TechSource India','sales@techsource.example','Bengaluru'),
('Bright Books','orders@brightbooks.example','Pune'),
('HomeKart Supply','support@homekart.example','Chennai');

INSERT INTO products (product_name, category_id, supplier_id, unit_price) VALUES
('Wireless Mouse',1,1,799.00),
('Mechanical Keyboard',1,1,2499.00),
('USB-C Hub',1,1,1899.00),
('SQL Fundamentals',2,2,599.00),
('Clean Code',2,2,850.00),
('Desk Lamp',3,3,999.00),
('Water Bottle',3,3,399.00),
('Laptop Sleeve',4,1,699.00);

INSERT INTO inventory (product_id, quantity_in_stock, reorder_level) VALUES
(1,50,10),(2,25,5),(3,18,4),(4,40,8),
(5,30,6),(6,20,5),(7,60,12),(8,15,4);

INSERT INTO orders (customer_id, order_date, status) VALUES
(1,'2026-10-02 10:15:00','DELIVERED'),
(2,'2026-10-05 14:20:00','DELIVERED'),
(1,'2026-10-18 09:30:00','SHIPPED'),
(3,'2026-11-01 11:00:00','PROCESSING'),
(4,'2026-11-04 16:45:00','CANCELLED'),
(5,'2026-11-10 13:10:00','PLACED');

-- Items for orders 1-4 and 6. Order 5 is cancelled and has no items in this sample.
-- Triggers automatically deduct the quantities from inventory.
INSERT INTO order_items (order_id, product_id, quantity, unit_price) VALUES
(1,1,2,799.00),(1,4,1,599.00),
(2,2,1,2499.00),(2,6,1,999.00),
(3,3,1,1899.00),(3,5,2,850.00),
(4,1,1,799.00),(4,7,3,399.00),
(6,8,1,699.00);

INSERT INTO payments (order_id, amount, payment_method, payment_status, transaction_reference) VALUES
(1,2197.00,'UPI','SUCCESS','TXN-10001'),
(2,3498.00,'CARD','SUCCESS','TXN-10002'),
(3,3599.00,'NET_BANKING','SUCCESS','TXN-10003'),
(4,1996.00,'UPI','PENDING','TXN-10004'),
(6,699.00,'COD','PENDING','TXN-10006');

-- Views: reusable reporting queries.
CREATE VIEW vw_order_summary AS
SELECT
    o.order_id,
    o.order_date,
    o.status,
    c.customer_id,
    c.full_name AS customer_name,
    c.email,
    COALESCE(item_totals.order_total, 0.00) AS order_total,
    COALESCE(payment_totals.successful_payment_total, 0.00) AS successful_payment_total
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
LEFT JOIN (
    SELECT order_id, SUM(line_total) AS order_total
    FROM order_items
    GROUP BY order_id
) item_totals ON item_totals.order_id = o.order_id
LEFT JOIN (
    SELECT order_id, SUM(amount) AS successful_payment_total
    FROM payments
    WHERE payment_status = 'SUCCESS'
    GROUP BY order_id
) payment_totals ON payment_totals.order_id = o.order_id;

CREATE VIEW vw_product_sales AS
SELECT
    pr.product_id,
    pr.product_name,
    ca.category_name,
    COALESCE(SUM(CASE WHEN o.status <> 'CANCELLED' THEN oi.quantity ELSE 0 END), 0)
        AS units_sold,
    COALESCE(SUM(CASE WHEN o.status <> 'CANCELLED' THEN oi.line_total ELSE 0 END), 0.00)
        AS sales_value,
    i.quantity_in_stock
FROM products pr
JOIN categories ca ON ca.category_id = pr.category_id
JOIN inventory i ON i.product_id = pr.product_id
LEFT JOIN order_items oi ON oi.product_id = pr.product_id
LEFT JOIN orders o ON o.order_id = oi.order_id
GROUP BY pr.product_id, pr.product_name, ca.category_name, i.quantity_in_stock;

-- Stored procedure: retrieve a customer's orders and totals.
DELIMITER $$
CREATE PROCEDURE sp_customer_order_summary(IN p_customer_id INT)
BEGIN
    SELECT order_id, order_date, status, order_total, successful_payment_total
    FROM vw_order_summary
    WHERE customer_id = p_customer_id
    ORDER BY order_date DESC;
END$$
DELIMITER ;

-- ================================================================
-- REPORT QUERIES: run individually after the setup script completes.
-- ================================================================

-- 1. Display all customers.
-- SELECT * FROM customers;

-- 2. Products with category and supplier names.
-- SELECT p.product_name, c.category_name, s.supplier_name, p.unit_price
-- FROM products p
-- JOIN categories c ON c.category_id = p.category_id
-- JOIN suppliers s ON s.supplier_id = p.supplier_id;

-- 3. Top 5 best-selling products by units sold (excluding cancelled orders).
-- SELECT * FROM vw_product_sales ORDER BY units_sold DESC LIMIT 5;

-- 4. Customers who have never placed an order.
-- SELECT c.customer_id, c.full_name
-- FROM customers c
-- LEFT JOIN orders o ON o.customer_id = c.customer_id
-- WHERE o.order_id IS NULL;

-- 5. Total successful revenue.
-- SELECT SUM(amount) AS total_revenue
-- FROM payments WHERE payment_status = 'SUCCESS';

-- 6. Products below their reorder level.
-- SELECT p.product_name, i.quantity_in_stock, i.reorder_level
-- FROM inventory i JOIN products p ON p.product_id = i.product_id
-- WHERE i.quantity_in_stock < i.reorder_level;

-- 7. Customer spending from successful payments.
-- SELECT c.customer_id, c.full_name, SUM(p.amount) AS total_spent
-- FROM customers c JOIN orders o ON o.customer_id = c.customer_id
-- JOIN payments p ON p.order_id = o.order_id
-- WHERE p.payment_status = 'SUCCESS'
-- GROUP BY c.customer_id, c.full_name
-- ORDER BY total_spent DESC;

-- 8. Monthly successful revenue.
-- SELECT DATE_FORMAT(payment_date, '%Y-%m') AS sales_month, SUM(amount) AS revenue
-- FROM payments WHERE payment_status = 'SUCCESS'
-- GROUP BY DATE_FORMAT(payment_date, '%Y-%m') ORDER BY sales_month;

-- 9. Products priced above the average product price (subquery).
-- SELECT product_name, unit_price FROM products
-- WHERE unit_price > (SELECT AVG(unit_price) FROM products);

-- 10. Rank products by sales value (window function).
-- SELECT product_name, sales_value,
--        DENSE_RANK() OVER (ORDER BY sales_value DESC) AS sales_rank
-- FROM vw_product_sales;

-- 11. Orders with a total value greater than 1,000 (CTE).
-- WITH order_totals AS (
--     SELECT order_id, SUM(line_total) AS total_value
--     FROM order_items GROUP BY order_id
-- )
-- SELECT * FROM order_totals WHERE total_value > 1000;

-- 12. Count orders by status.
-- SELECT status, COUNT(*) AS order_count FROM orders GROUP BY status;

-- 13. Find the second-highest distinct product price.
-- SELECT MAX(unit_price) AS second_highest_price FROM products
-- WHERE unit_price < (SELECT MAX(unit_price) FROM products);

-- 14. View order summaries.
-- SELECT * FROM vw_order_summary ORDER BY order_date DESC;

-- 15. Call the stored procedure for customer 1.
-- CALL sp_customer_order_summary(1);

-- TRANSACTION EXAMPLE: run as a separate test, then inspect stock.
-- START TRANSACTION;
-- UPDATE inventory SET quantity_in_stock = quantity_in_stock - 1 WHERE product_id = 1;
-- ROLLBACK;
-- SELECT * FROM inventory WHERE product_id = 1;
