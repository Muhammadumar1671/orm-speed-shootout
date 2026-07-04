package com.bench.model;

import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

@Entity
@Table(name = "products")
public class Product {
    @Id
    private Integer id;
    private String name;

    public Integer getId() { return id; }
    public String getName() { return name; }
}
