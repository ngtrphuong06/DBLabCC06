import React, { useEffect, useState } from "react";
import { errorMessage } from "../services/api";
import { voucherApi, type VoucherItem } from "../services/groupCApi";

export default function VoucherManager() {
  const [vouchers, setVouchers] = useState<VoucherItem[]>([]);
  const [search, setSearch] = useState("");
  const [statusFilter, setStatusFilter] = useState("ALL");
  const [sort, setSort] = useState("valid_to_desc");
  const [editingCode, setEditingCode] = useState<string | null>(null);

  const [form, setForm] = useState({
    voucher_code: "",
    discount_type: "AMOUNT" as "AMOUNT" | "PERCENTAGE",
    discount_value: "",
    min_order_value: "0",
    valid_from: "",
    valid_to: "",
    account_id: "",
  });

  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);

  const loadData = async () => {
    try {
      const rows = await voucherApi.list({ search, status: statusFilter, sort });
      setVouchers(rows);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  useEffect(() => {
    loadData();
  }, [search, statusFilter, sort]);

  const resetForm = () => {
    setEditingCode(null);
    setForm({
      voucher_code: "",
      discount_type: "AMOUNT",
      discount_value: "",
      min_order_value: "0",
      valid_from: "",
      valid_to: "",
      account_id: "",
    });
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setSuccessMsg(null);

    const val = Number(form.discount_value);
    if (!form.voucher_code.trim()) return setErrorMsg("Please enter a voucher code.");
    if (isNaN(val) || val <= 0) return setErrorMsg("Discount value must be greater than 0.");
    if (form.discount_type === "PERCENTAGE" && val > 100) {
      return setErrorMsg("Discount percentage cannot exceed 100%.");
    }
    if (!form.valid_from || !form.valid_to || form.valid_from > form.valid_to) {
      return setErrorMsg("Valid-from date must be earlier than or equal to valid-to date.");
    }

    const payload = {
      voucher_code: form.voucher_code.trim().toUpperCase(),
      discount_type: form.discount_type,
      discount_value: val,
      min_order_value: Number(form.min_order_value || 0),
      valid_from: form.valid_from.replace("T", " ") + ":00",
      valid_to: form.valid_to.replace("T", " ") + ":00",
      account_id: form.account_id.trim() || null,
    };

    try {
      if (editingCode) {
        const res = await voucherApi.update(editingCode, payload);
        setSuccessMsg(res.message);
      } else {
        const res = await voucherApi.create(payload);
        setSuccessMsg(res.message);
      }
      resetForm();
      loadData();
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const handleEdit = (v: VoucherItem) => {
    setEditingCode(v.voucher_code);
    setErrorMsg(null);
    setSuccessMsg(null);
    setForm({
      voucher_code: v.voucher_code,
      discount_type: v.discount_amount !== null ? "AMOUNT" : "PERCENTAGE",
      discount_value: String(v.discount_amount ?? v.discount_percentage ?? ""),
      min_order_value: String(v.min_order_value),
      valid_from: v.valid_from.slice(0, 16).replace(" ", "T"),
      valid_to: v.valid_to.slice(0, 16).replace(" ", "T"),
      account_id: v.account_id ?? "",
    });
  };

  const handleDelete = async (code: string) => {
    if (!window.confirm(`Delete voucher ${code}?`)) return;
    setErrorMsg(null);
    setSuccessMsg(null);
    try {
      const res = await voucherApi.remove(code);
      setSuccessMsg(res.message);
      loadData();
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  return (
    <div className="manager-container">
      <h2>Voucher Management</h2>

      {errorMsg && <div className="alert alert-error">{errorMsg}</div>}
      {successMsg && <div className="alert alert-success">{successMsg}</div>}

      <form onSubmit={handleSubmit} className="manager-form">
        <div className="form-grid">
          <label>
            Voucher Code *
            <input
              type="text"
              disabled={!!editingCode}
              value={form.voucher_code}
              onChange={(e) => setForm({ ...form, voucher_code: e.target.value.toUpperCase() })}
              placeholder="e.g. CGV50K"
            />
          </label>

          <label>
            Discount Type *
            <select
              value={form.discount_type}
              onChange={(e) =>
                setForm({ ...form, discount_type: e.target.value as "AMOUNT" | "PERCENTAGE" })
              }
            >
              <option value="AMOUNT">Fixed Amount (VND)</option>
              <option value="PERCENTAGE">Percentage (%)</option>
            </select>
          </label>

          <label>
            Discount Value *
            <input
              type="number"
              step="0.01"
              value={form.discount_value}
              onChange={(e) => setForm({ ...form, discount_value: e.target.value })}
              placeholder={form.discount_type === "AMOUNT" ? "50000" : "10"}
            />
          </label>

          <label>
            Minimum Order Value (VND)
            <input
              type="number"
              min="0"
              value={form.min_order_value}
              onChange={(e) => setForm({ ...form, min_order_value: e.target.value })}
            />
          </label>

          <label>
            Valid From *
            <input
              type="datetime-local"
              value={form.valid_from}
              onChange={(e) => setForm({ ...form, valid_from: e.target.value })}
            />
          </label>

          <label>
            Valid To *
            <input
              type="datetime-local"
              value={form.valid_to}
              onChange={(e) => setForm({ ...form, valid_to: e.target.value })}
            />
          </label>

          <label>
            Owner Account ID (leave blank for public)
            <input
              type="text"
              value={form.account_id}
              onChange={(e) => setForm({ ...form, account_id: e.target.value })}
              placeholder="e.g. CUST001"
            />
          </label>
        </div>

        <div className="form-actions">
          <button type="submit">{editingCode ? "Update Voucher" : "Add Voucher"}</button>
          {editingCode && (
            <button type="button" onClick={resetForm}>
              Cancel
            </button>
          )}
        </div>
      </form>

      <div className="filter-bar">
        <input
          type="text"
          placeholder="Search by voucher code or customer..."
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <select value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
          <option value="ALL">All Statuses</option>
          <option value="ACTIVE">Active</option>
          <option value="USED">Used</option>
          <option value="EXPIRED">Expired</option>
        </select>
        <select value={sort} onChange={(e) => setSort(e.target.value)}>
          <option value="valid_to_desc">Latest Expiry</option>
          <option value="valid_to_asc">Earliest Expiry</option>
          <option value="min_order_asc">Min Order: Low to High</option>
          <option value="code_asc">Code: A - Z</option>
        </select>
      </div>

      <table className="data-table">
        <thead>
          <tr>
            <th>Code</th>
            <th>Discount</th>
            <th>Min Order</th>
            <th>Validity Period</th>
            <th>Owner</th>
            <th>Status</th>
            <th>Actions</th>
          </tr>
        </thead>
        <tbody>
          {vouchers.map((v) => (
            <tr key={v.voucher_code}>
              <td>
                <strong>{v.voucher_code}</strong>
              </td>
              <td>
                {v.discount_amount !== null
                  ? `${Number(v.discount_amount).toLocaleString()} VND`
                  : `${v.discount_percentage}%`}
              </td>
              <td>{Number(v.min_order_value).toLocaleString()} VND</td>
              <td>
                {v.valid_from} → {v.valid_to}
              </td>
              <td>{v.account_id ? `${v.account_id} (${v.owner_name ?? ""})` : "Public"}</td>
              <td>
                {v.computed_status}
                {v.used_in_booking_id ? ` (#${v.used_in_booking_id})` : ""}
              </td>
              <td>
                <button onClick={() => handleEdit(v)}>Edit</button>
                <button onClick={() => handleDelete(v.voucher_code)}>Delete</button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
