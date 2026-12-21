import io
from typing import Any

from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from docx import Document
from docx.shared import Inches, Pt
from reportlab.lib.pagesizes import letter
from reportlab.pdfgen import canvas

# ── Excel generation ────────────────────────────────────────────────

THIN_BORDER = Border(
    left=Side(style='thin'), right=Side(style='thin'),
    top=Side(style='thin'), bottom=Side(style='thin'),
)
HEADER_FILL = PatternFill(start_color='4472C4', end_color='4472C4', fill_type='solid')
HEADER_FONT = Font(color='FFFFFF', bold=True, size=11)


def _style_header(ws, headers: list[str]):
    for col, name in enumerate(headers, 1):
        cell = ws.cell(row=1, column=col, value=name)
        cell.font = HEADER_FONT
        cell.fill = HEADER_FILL
        cell.alignment = Alignment(horizontal='center')
        cell.border = THIN_BORDER
    ws.freeze_panes = 'A2'


def _style_data(ws, row: int, col_count: int):
    for col in range(1, col_count + 1):
        cell = ws.cell(row=row, column=col)
        cell.border = THIN_BORDER
        cell.alignment = Alignment(horizontal='center')


def export_projects_xlsx(projects: list) -> io.BytesIO:
    wb = Workbook()
    ws = wb.active
    ws.title = 'Projects'
    headers = ['ID', 'Name', 'Location', 'Region', 'Area (sqft)', 'Bathrooms', 'Floors', 'Status', 'Created']
    _style_header(ws, headers)
    for i, p in enumerate(projects, 2):
        ws.cell(row=i, column=1, value=p.id)
        ws.cell(row=i, column=2, value=p.name)
        ws.cell(row=i, column=3, value=p.location)
        ws.cell(row=i, column=4, value=p.region)
        ws.cell(row=i, column=5, value=p.area_sqft)
        ws.cell(row=i, column=6, value=p.bathrooms)
        ws.cell(row=i, column=7, value=p.floors)
        ws.cell(row=i, column=8, value=p.status)
        ws.cell(row=i, column=9, value=p.created_at.isoformat() if p.created_at else '')
        _style_data(ws, i, len(headers))
    ws.column_dimensions['A'].width = 8
    ws.column_dimensions['B'].width = 30
    for c in 'CDEFGH':
        ws.column_dimensions[c].width = 18
    buf = io.BytesIO()
    wb.save(buf)
    buf.seek(0)
    return buf


def export_materials_xlsx(materials: list) -> io.BytesIO:
    wb = Workbook()
    ws = wb.active
    ws.title = 'Materials'
    headers = ['ID', 'Name', 'Category', 'Unit', 'Unit Price', 'Region']
    _style_header(ws, headers)
    for i, m in enumerate(materials, 2):
        ws.cell(row=i, column=1, value=m.id)
        ws.cell(row=i, column=2, value=m.name)
        ws.cell(row=i, column=3, value=m.category)
        ws.cell(row=i, column=4, value=m.unit)
        ws.cell(row=i, column=5, value=float(m.unit_price))
        ws.cell(row=i, column=6, value=m.region)
        _style_data(ws, i, len(headers))
    ws.column_dimensions['A'].width = 8
    ws.column_dimensions['B'].width = 30
    for c in 'CDEF':
        ws.column_dimensions[c].width = 18
    buf = io.BytesIO()
    wb.save(buf)
    buf.seek(0)
    return buf


def export_boq_xlsx(boq_items: list) -> io.BytesIO:
    wb = Workbook()
    ws = wb.active
    ws.title = 'BOQ'
    headers = ['ID', 'Item Code', 'Description', 'Quantity', 'Unit', 'Rate', 'Amount', 'Category', 'Project']
    _style_header(ws, headers)
    for i, b in enumerate(boq_items, 2):
        ws.cell(row=i, column=1, value=b.id)
        ws.cell(row=i, column=2, value=b.item_code)
        ws.cell(row=i, column=3, value=b.description)
        ws.cell(row=i, column=4, value=float(b.quantity))
        ws.cell(row=i, column=5, value=b.unit)
        ws.cell(row=i, column=6, value=float(b.rate))
        ws.cell(row=i, column=7, value=float(b.amount) if b.amount else 0)
        ws.cell(row=i, column=8, value=b.category)
        ws.cell(row=i, column=9, value=str(b.project_id))
        _style_data(ws, i, len(headers))
    ws.column_dimensions['A'].width = 8
    ws.column_dimensions['B'].width = 12
    ws.column_dimensions['C'].width = 40
    for c in 'DEFGH':
        ws.column_dimensions[c].width = 14
    buf = io.BytesIO()
    wb.save(buf)
    buf.seek(0)
    return buf


def export_estimates_xlsx(estimates: list) -> io.BytesIO:
    wb = Workbook()
    ws = wb.active
    ws.title = 'Estimates'
    headers = ['ID', 'Item', 'Description', 'Quantity', 'Unit', 'Rate', 'Amount', 'Phase', 'Project']
    _style_header(ws, headers)
    for i, e in enumerate(estimates, 2):
        ws.cell(row=i, column=1, value=e.id)
        ws.cell(row=i, column=2, value=e.item_name)
        ws.cell(row=i, column=3, value=e.description)
        ws.cell(row=i, column=4, value=float(e.quantity))
        ws.cell(row=i, column=5, value=e.unit)
        ws.cell(row=i, column=6, value=float(e.rate))
        ws.cell(row=i, column=7, value=float(e.amount) if e.amount else 0)
        ws.cell(row=i, column=8, value=e.phase.name if e.phase else '')
        ws.cell(row=i, column=9, value=str(e.project_id) if e.project_id else '')
        _style_data(ws, i, len(headers))
    ws.column_dimensions['A'].width = 8
    ws.column_dimensions['B'].width = 30
    ws.column_dimensions['C'].width = 40
    for c in 'DEFGHI':
        ws.column_dimensions[c].width = 14
    buf = io.BytesIO()
    wb.save(buf)
    buf.seek(0)
    return buf


def import_from_xlsx(file_bytes: bytes, model_class, field_map: dict[str, str]) -> tuple[int, list[str]]:
    from openpyxl import load_workbook
    wb = load_workbook(io.BytesIO(file_bytes))
    ws = wb.active
    rows_iter = ws.iter_rows(min_row=2, values_only=True)
    headers = [cell.value for cell in ws[1]]
    created = 0
    errors = []
    for row in rows_iter:
        if all(v is None for v in row):
            continue
        kwargs = {}
        try:
            for col_idx, val in enumerate(row):
                if col_idx < len(headers) and headers[col_idx]:
                    field_name = field_map.get(headers[col_idx])
                    if field_name:
                        kwargs[field_name] = val
            if kwargs:
                model_class.objects.create(**kwargs)
                created += 1
        except Exception as exc:
            errors.append(str(exc))
    return created, errors


# ── PDF generation ──────────────────────────────────────────────────

def generate_estimate_pdf(estimate) -> io.BytesIO:
    buf = io.BytesIO()
    pdf = canvas.Canvas(buf, pagesize=letter)
    w, h = letter
    pdf.setFont('Helvetica-Bold', 18)
    pdf.drawString(50, h - 50, 'Estimate')
    pdf.setFont('Helvetica', 11)
    y = h - 80
    lines = [
        f'Item: {estimate.item_name}',
        f'Description: {estimate.description or "—"}',
        f'Quantity: {estimate.quantity} {estimate.unit}',
        f'Rate: ${estimate.rate}',
        f'Amount: ${estimate.amount}',
        f'Phase: {estimate.phase.name if estimate.phase else "—"}',
        f'Project ID: {estimate.project_id or "—"}',
        f'Created: {estimate.created_at.isoformat() if estimate.created_at else "—"}',
    ]
    for line in lines:
        pdf.drawString(50, y, line)
        y -= 18
    pdf.save()
    buf.seek(0)
    return buf


def generate_project_report_pdf(project, estimates: list, boq_items: list) -> io.BytesIO:
    buf = io.BytesIO()
    pdf = canvas.Canvas(buf, pagesize=letter)
    w, h = letter
    pdf.setFont('Helvetica-Bold', 20)
    pdf.drawString(50, h - 50, f'Project Report: {project.name}')
    y = h - 80
    pdf.setFont('Helvetica', 11)
    for label, val in [('Location', project.location), ('Region', project.region),
                        ('Area', f'{project.area_sqft} sqft' if project.area_sqft else '—'),
                        ('Status', project.status), ('Created', project.created_at.isoformat() if project.created_at else '—')]:
        pdf.drawString(50, y, f'{label}: {val}')
        y -= 16
    y -= 10
    pdf.setFont('Helvetica-Bold', 14)
    pdf.drawString(50, y, 'Estimates')
    y -= 20
    pdf.setFont('Helvetica', 10)
    total = 0
    for e in estimates:
        if y < 60:
            pdf.showPage()
            y = h - 50
            pdf.setFont('Helvetica', 10)
        pdf.drawString(50, y, f'{e.item_name}: ${e.amount} ({e.quantity} {e.unit} @ ${e.rate})')
        total += float(e.amount) if e.amount else 0
        y -= 14
    if not estimates:
        pdf.drawString(50, y, 'No estimates.')
        y -= 14
    pdf.setFont('Helvetica-Bold', 11)
    pdf.drawString(50, y, f'Estimate Total: ${round(total, 2)}')
    y -= 25
    pdf.setFont('Helvetica-Bold', 14)
    pdf.drawString(50, y, 'Bill of Quantities')
    y -= 20
    pdf.setFont('Helvetica', 10)
    boq_total = 0
    for b in boq_items:
        if y < 60:
            pdf.showPage()
            y = h - 50
            pdf.setFont('Helvetica', 10)
        pdf.drawString(50, y, f'{b.item_code or "—"} {b.description[:60]}: ${b.amount} ({b.quantity} {b.unit} @ ${b.rate})')
        boq_total += float(b.amount) if b.amount else 0
        y -= 14
    if not boq_items:
        pdf.drawString(50, y, 'No BOQ items.')
    else:
        pdf.setFont('Helvetica-Bold', 11)
        pdf.drawString(50, y - 4, f'BOQ Total: ${round(boq_total, 2)}')
    pdf.save()
    buf.seek(0)
    return buf


# ── Word (docx) generation ──────────────────────────────────────────

def generate_project_report_docx(project, estimates: list, boq_items: list) -> io.BytesIO:
    doc = Document()
    doc.add_heading(f'Project Report: {project.name}', 0)
    doc.add_paragraph(f'Location: {project.location or "—"}')
    doc.add_paragraph(f'Region: {project.region or "—"}')
    doc.add_paragraph(f'Area: {project.area_sqft} sqft' if project.area_sqft else 'Area: —')
    doc.add_paragraph(f'Status: {project.status}')
    doc.add_paragraph(f'Created: {project.created_at.isoformat() if project.created_at else "—"}')
    doc.add_heading('Estimates', 1)
    total = 0
    for e in estimates:
        p = doc.add_paragraph(f'{e.item_name}: ${e.amount} ({e.quantity} {e.unit} @ ${e.rate})')
        total += float(e.amount) if e.amount else 0
    if not estimates:
        doc.add_paragraph('No estimates.')
    doc.add_paragraph(f'Estimate Total: ${round(total, 2)}')
    doc.add_heading('Bill of Quantities', 1)
    boq_total = 0
    for b in boq_items:
        doc.add_paragraph(f'{b.item_code or "—"} {b.description[:80]}: ${b.amount} ({b.quantity} {b.unit} @ ${b.rate})')
        boq_total += float(b.amount) if b.amount else 0
    if not boq_items:
        doc.add_paragraph('No BOQ items.')
    else:
        doc.add_paragraph(f'BOQ Total: ${round(boq_total, 2)}')
    buf = io.BytesIO()
    doc.save(buf)
    buf.seek(0)
    return buf
