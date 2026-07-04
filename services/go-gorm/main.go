// Go + GORM + chi service. Implements bench/CONTRACT.md.
package main

import (
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"os"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/shopspring/decimal"
	"gorm.io/driver/postgres"
	"gorm.io/gorm"
	"gorm.io/gorm/logger"
)

// --- GORM models (mapped to db/schema.sql tables) --------------------------

type User struct {
	ID        uint      `gorm:"primaryKey"`
	Email     string
	FullName  string
	Country   string
	CreatedAt time.Time
}

func (User) TableName() string { return "users" }

type Product struct {
	ID   uint `gorm:"primaryKey"`
	Name string
}

func (Product) TableName() string { return "products" }

type Order struct {
	ID          uint64 `gorm:"primaryKey"`
	UserID      uint
	Status      string
	TotalAmount decimal.Decimal `gorm:"column:total_amount"`
	CreatedAt   time.Time
	User        User        `gorm:"foreignKey:UserID"`
	Items       []OrderItem `gorm:"foreignKey:OrderID"`
}

func (Order) TableName() string { return "orders" }

type OrderItem struct {
	ID        uint64 `gorm:"primaryKey"`
	OrderID   uint64
	ProductID uint
	Quantity  int
	UnitPrice decimal.Decimal `gorm:"column:unit_price"`
	Product   Product         `gorm:"foreignKey:ProductID"`
}

func (OrderItem) TableName() string { return "order_items" }

// --- response shapes (shopspring decimal marshals to a quoted JSON string) --

type userResp struct {
	ID       uint   `json:"id"`
	Email    string `json:"email"`
	FullName string `json:"full_name"`
	Country  string `json:"country"`
}

type itemResp struct {
	ID          uint64          `json:"id"`
	ProductID   uint            `json:"product_id"`
	ProductName string          `json:"product_name"`
	Quantity    int             `json:"quantity"`
	UnitPrice   decimal.Decimal `json:"unit_price"`
}

type orderResp struct {
	ID          uint64          `json:"id"`
	Status      string          `json:"status"`
	TotalAmount decimal.Decimal `json:"total_amount"`
	CreatedAt   time.Time       `json:"created_at"`
	User        userResp        `json:"user"`
	Items       []itemResp      `json:"items"`
}

type listRow struct {
	ID          uint64          `json:"id"`
	Status      string          `json:"status"`
	TotalAmount decimal.Decimal `json:"total_amount" gorm:"column:total_amount"`
	CreatedAt   time.Time       `json:"created_at"`
	UserEmail   string          `json:"user_email" gorm:"column:user_email"`
	ItemCount   int64           `json:"item_count" gorm:"column:item_count"`
}

type topProduct struct {
	ProductID     uint            `json:"product_id" gorm:"column:product_id"`
	ProductName   string          `json:"product_name" gorm:"column:product_name"`
	TotalQuantity int64           `json:"total_quantity" gorm:"column:total_quantity"`
	TotalRevenue  decimal.Decimal `json:"total_revenue" gorm:"column:total_revenue"`
	LineItemCount int64           `json:"line_item_count" gorm:"column:line_item_count"`
}

var db *gorm.DB

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func health(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func getOrder(w http.ResponseWriter, r *http.Request) {
	id, err := strconv.ParseUint(chi.URLParam(r, "id"), 10, 64)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"detail": "bad id"})
		return
	}

	var order Order
	err = db.Preload("User").Preload("Items.Product").First(&order, id).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"detail": "order not found"})
		return
	} else if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"detail": err.Error()})
		return
	}

	items := make([]itemResp, len(order.Items))
	for i, it := range order.Items {
		items[i] = itemResp{
			ID: it.ID, ProductID: it.ProductID, ProductName: it.Product.Name,
			Quantity: it.Quantity, UnitPrice: it.UnitPrice,
		}
	}
	writeJSON(w, http.StatusOK, orderResp{
		ID: order.ID, Status: order.Status, TotalAmount: order.TotalAmount,
		CreatedAt: order.CreatedAt,
		User: userResp{
			ID: order.User.ID, Email: order.User.Email,
			FullName: order.User.FullName, Country: order.User.Country,
		},
		Items: items,
	})
}

func listOrders(w http.ResponseWriter, r *http.Request) {
	status := r.URL.Query().Get("status")
	limit := clamp(queryInt(r, "limit", 50), 1, 200)
	offset := queryInt(r, "offset", 0)
	if offset < 0 {
		offset = 0
	}

	q := db.Table("orders o").
		Select(`o.id, o.status, o.total_amount, o.created_at, u.email AS user_email,
		        (SELECT count(*) FROM order_items oi WHERE oi.order_id = o.id) AS item_count`).
		Joins("JOIN users u ON u.id = o.user_id")
	if status != "" {
		q = q.Where("o.status = ?", status)
	}
	var rows []listRow
	if err := q.Order("o.created_at DESC").Limit(limit).Offset(offset).Scan(&rows).Error; err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"detail": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"limit": limit, "offset": offset, "count": len(rows), "orders": rows,
	})
}

func topProducts(w http.ResponseWriter, r *http.Request) {
	limit := clamp(queryInt(r, "limit", 10), 1, 100)
	// step 1: aggregate by product_id only (fast parallel hash aggregate)
	var rows []topProduct
	err := db.Table("order_items").
		Select(`product_id,
		        sum(quantity) AS total_quantity,
		        sum(quantity * unit_price) AS total_revenue,
		        count(*) AS line_item_count`).
		Group("product_id").
		Order("total_revenue DESC").
		Limit(limit).Scan(&rows).Error
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"detail": err.Error()})
		return
	}
	// step 2: look up names for just the top N
	ids := make([]uint, len(rows))
	for i, r := range rows {
		ids[i] = r.ProductID
	}
	var products []Product
	db.Where("id IN ?", ids).Find(&products)
	names := make(map[uint]string, len(products))
	for _, p := range products {
		names[p.ID] = p.Name
	}
	for i := range rows {
		rows[i].ProductName = names[rows[i].ProductID]
	}
	writeJSON(w, http.StatusOK, map[string]any{"top_products": rows})
}

func queryInt(r *http.Request, key string, def int) int {
	if v := r.URL.Query().Get(key); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return def
}

func clamp(v, lo, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

func main() {
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		dsn = "postgresql://umar@localhost:5432/orm_bench"
	}
	poolSize := 20
	if v := os.Getenv("POOL_SIZE"); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			poolSize = n
		}
	}

	var err error
	db, err = gorm.Open(postgres.Open(dsn), &gorm.Config{
		Logger:      logger.Default.LogMode(logger.Silent),
		PrepareStmt: true,
	})
	if err != nil {
		log.Fatalf("db open: %v", err)
	}
	sqlDB, err := db.DB()
	if err != nil {
		log.Fatalf("db handle: %v", err)
	}
	sqlDB.SetMaxOpenConns(poolSize)
	sqlDB.SetMaxIdleConns(poolSize)
	sqlDB.SetConnMaxLifetime(time.Hour)

	r := chi.NewRouter()
	r.Get("/health", health)
	r.Get("/orders/{id}", getOrder)
	r.Get("/orders", listOrders)
	r.Get("/stats/top-products", topProducts)

	port := os.Getenv("GO_PORT")
	if port == "" {
		port = "8004"
	}
	log.Printf("go-gorm listening on %s (pool=%d)", port, poolSize)
	if err := http.ListenAndServe("0.0.0.0:"+port, r); err != nil {
		log.Fatal(err)
	}
}
