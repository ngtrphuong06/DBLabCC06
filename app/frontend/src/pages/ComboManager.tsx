import React, { useEffect, useState } from "react";
import { errorMessage } from "../services/api";
import { comboApi, type ComboItem } from "../services/groupCApi";

export default function ComboManager() {
  const [combos, setCombos] = useState<ComboItem[]>([]);
  const [search, setSearch] = useState("");
  const [statusFilter, setStatusFilter] = useState("ALL");
  const [sort, setSort] = useState("id_asc");
  const [editingId, setEditingId] = useState<number | null>(null);

  const [form, setForm] = useState({
    name: "",
    description: "",
    image_url: "",
    status: "Available" as "Available" | "Unavailable",
    price: "",
  });

  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);

  const loadData = async () => {
    try {
      const rows = await comboApi.list({ search, status: statusFilter, sort });
      setCombos(rows);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  useEffect(() => {
    loadData();
  }, [search, statusFilter, sort]);

  const resetForm = () => {
    setEditingId(null);
    setForm({ name: "", description: "", image_url: "", status: "Available", price: "" });
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setSuccessMsg(null);

    if (!form.name.trim()) return setErrorMsg("Please enter a combo name.");
    if (form.price === "" || Number(form.price) < 0) {
      return setErrorMsg("Combo price must be 0 or greater.");
    }

    const payload = {
      name: form.name.trim(),
      description: form.description.trim() || null,
      image_url: form.image_url.trim() || null,
      status: form.status,
      price: Number(form.price),
    };

    try {
      if (editingId !== null) {
        const res = await comboApi.update(editingId, payload);
        setSuccessMsg(res.message);
      } else {
        const res = await comboApi.create(payload);
        setSuccessMsg(res.message);
      }
      resetForm();
      loadData();
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const handleEdit = (c: ComboItem) => {
    setEditingId(c.combo_id);
    setErrorMsg(null);
    setSuccessMsg(null);
    setForm({
      name: c.name,
      description: c.description ?? "",
      image_url: c.image_url ?? "",
      status: c.status,
      price: String(c.price),
    });
  };

  const handleDelete = async (id: number) => {
    if (!window.confirm(`Delete combo #${id}?`)) return;
    setErrorMsg(null);
    setSuccessMsg(null);
    try {
      const res = await comboApi.remove(id);
      setSuccessMsg(res.message);
      loadData();
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  return (
    <div className="manager-container">
      <h2>Combo Item Management</h2>

      {errorMsg && <div className="alert alert-error">{errorMsg}</div>}
      {successMsg && <div className="alert alert-success">{successMsg}</div>}

      <form onSubmit={handleSubmit} className="manager-form">
        <div className="form-grid">
          <label>
            Combo Name *
            <input
              type="text"
              value={form.name}
              onChange={(e) => setForm({ ...form, name: e.target.value })}
              placeholder="e.g. CGV Couple Combo"
            />
          </label>

          <label>
            Price (VND) *
            <input
              type="number"
              min="0"
              value={form.price}
              onChange={(e) => setForm({ ...form, price: e.target.value })}
            />
          </label>

          <label>
            Status
            <select
              value={form.status}
              onChange={(e) =>
                setForm({ ...form, status: e.target.value as "Available" | "Unavailable" })
              }
            >
              <option value="Available">Available</option>
              <option value="Unavailable">Unavailable</option>
            </select>
          </label>

          <label>
            Description
            <input
              type="text"
              value={form.description}
              onChange={(e) => setForm({ ...form, description: e.target.value })}
              placeholder="1 Large Popcorn + 2 Extra Large Drinks"
            />
          </label>
        </div>

        <div className="form-actions">
          <button type="submit">{editingId !== null ? "Update Combo" : "Add Combo"}</button>
          {editingId !== null && (
            <button type="button" onClick={resetForm}>
              Cancel
            </button>
          )}
        </div>
      </form>

      <div className="filter-bar">
        <input
          type="text"
          placeholder="Search by combo name or description..."
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <select value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
          <option value="ALL">All Statuses</option>
          <option value="Available">Available</option>
          <option value="Unavailable">Unavailable</option>
        </select>
        <select value={sort} onChange={(e) => setSort(e.target.value)}>
          <option value="id_asc">ID: Ascending</option>
          <option value="price_asc">Price: Low to High</option>
          <option value="price_desc">Price: High to Low</option>
          <option value="name_asc">Name: A - Z</option>
        </select>
      </div>

      <table className="data-table">
        <thead>
          <tr>
            <th>ID</th>
            <th>Combo Name</th>
            <th>Description</th>
            <th>Price</th>
            <th>Status</th>
            <th>Actions</th>
          </tr>
        </thead>
        <tbody>
          {combos.map((c) => (
            <tr key={c.combo_id}>
              <td>#{c.combo_id}</td>
              <td>
                <strong>{c.name}</strong>
              </td>
              <td>{c.description}</td>
              <td>{Number(c.price).toLocaleString()} VND</td>
              <td>{c.status}</td>
              <td>
                <button onClick={() => handleEdit(c)}>Edit</button>
                <button onClick={() => handleDelete(c.combo_id)}>Delete</button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
