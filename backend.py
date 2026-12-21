"""
DEPRECATED: This Flask backend is superseded by the Django backend at dj_backend/.
All new development should use Django (manage.py) on port 8001.
This file remains for reference only.
"""

from flask import Flask, request, jsonify
from flask_cors import CORS
from datetime import datetime
import os

app = Flask(__name__)
CORS(app)

UPLOAD_FOLDER = 'uploads'
app.config['UPLOAD_FOLDER'] = UPLOAD_FOLDER


@app.route('/api/health')
def health():
    return jsonify({"status": "ok", "message": "Flask backend is deprecated. Use Django API instead."})


@app.route('/api/submit', methods=['POST'])
def submit_news():
    return jsonify({"error": "This endpoint is deprecated. Use the Django API at /api/submit"}), 410


@app.route('/api/news', methods=['GET'])
def get_news():
    return jsonify({"error": "This endpoint is deprecated. Use the Django API at /api/news"}), 410


@app.route('/api/generate-pdf', methods=['GET'])
def create_pdf():
    return jsonify({"error": "This endpoint is deprecated. Use the Django API at /api/generate-pdf"}), 410


@app.route('/api/search', methods=['GET'])
def search_news():
    return jsonify({"error": "This endpoint is deprecated. Use the Django API at /api/search"}), 410


if __name__ == '__main__':
    os.makedirs(UPLOAD_FOLDER, exist_ok=True)
    app.run(debug=True)
