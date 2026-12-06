import { pool } from "../config/db";
import type { RowDataPacket } from "mysql2";

export const getCombos = async ({ query }: { query: Record<string, string | undefined> }) => {
  const { search = "", status = "ALL", sort = "id_asc" } = query;

  let sql = `
    SELECT combo_id, name, description, image_url, status, price
    FROM Combo_item
    WHERE 1 = 1
  `;
  const params: unknown[] = [];

  if (search.trim()) {
    sql += ` AND (name LIKE ? OR description LIKE ?)`;
    const kw = `%${search.trim()}%`;
    params.push(kw, kw);
  }

  if (status !== "ALL") {
    sql += ` AND status = ?`;
    params.push(status);
  }

  const sortMap: Record<string, string> = {
    id_asc: "combo_id ASC",
    price_asc: "price ASC",
    price_desc: "price DESC",
    name_asc: "name ASC",
  };
  sql += ` ORDER BY ${sortMap[sort] || "combo_id ASC"}`;

  const [rows] = await pool.query<RowDataPacket[]>(sql, params);
  return { data: rows };
};

export const createCombo = async ({ body }: { body: any }) => {
  const { name, description, image_url, status, price } = body;
  await pool.query("CALL sp_insert_combo(?, ?, ?, ?, ?)", [
    name,
    description || null,
    image_url || null,
    status || "Available",
    Number(price),
  ]);
  return { message: "Combo created successfully." };
};

export const updateCombo = async ({ params, body }: { params: { id: string }; body: any }) => {
  const { name, description, image_url, status, price } = body;
  await pool.query("CALL sp_update_combo(?, ?, ?, ?, ?, ?)", [
    Number(params.id),
    name,
    description || null,
    image_url || null,
    status,
    Number(price),
  ]);
  return { message: "Combo updated successfully." };
};

export const deleteCombo = async ({ params }: { params: { id: string } }) => {
  await pool.query("CALL sp_delete_combo(?)", [Number(params.id)]);
  return { message: "Combo deleted successfully." };
};
