from django.contrib import admin
from .models import Story, UserSettings

admin.site.register(Story)
admin.site.register(UserSettings)
