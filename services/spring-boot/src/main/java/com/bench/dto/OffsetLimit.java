package com.bench.dto;

import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;

/** Pageable that supports an arbitrary offset (Spring's PageRequest is page-based). */
public class OffsetLimit implements Pageable {
    private final long offset;
    private final int limit;

    public OffsetLimit(long offset, int limit) {
        this.offset = Math.max(0, offset);
        this.limit = Math.max(1, limit);
    }

    @Override public int getPageNumber() { return (int) (offset / limit); }
    @Override public int getPageSize() { return limit; }
    @Override public long getOffset() { return offset; }
    @Override public Sort getSort() { return Sort.unsorted(); }
    @Override public Pageable next() { return new OffsetLimit(offset + limit, limit); }
    @Override public Pageable previousOrFirst() { return offset == 0 ? this : new OffsetLimit(Math.max(0, offset - limit), limit); }
    @Override public Pageable first() { return new OffsetLimit(0, limit); }
    @Override public Pageable withPage(int pageNumber) { return new OffsetLimit((long) pageNumber * limit, limit); }
    @Override public boolean hasPrevious() { return offset > 0; }
}
