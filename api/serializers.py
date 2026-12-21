from .models import Story


def story_to_dict(story):
    return {
        'id': story.id,
        'title': story.title,
        'body': story.body,
        'status': story.status,
        'category': story.category,
        'truth_index': story.truth_index,
        'truth_rationale': story.truth_rationale,
        'media_urls': story.media_urls,
        'location': story.location,
        'language': story.language,
        'source': story.source,
        'created_at': story.created_at.isoformat() if story.created_at else None,
        'updated_at': story.updated_at.isoformat() if story.updated_at else None,
        'published_at': story.published_at.isoformat() if story.published_at else None,
    }


def story_list_to_dict(story):
    return {
        'id': story.id,
        'title': story.title,
        'body': story.body,
        'status': story.status,
        'category': story.category,
        'truth_index': story.truth_index,
        'truth_rationale': story.truth_rationale,
        'media_urls': story.media_urls,
        'location': story.location,
        'language': story.language,
        'source': story.source,
        'created_at': story.created_at.isoformat() if story.created_at else None,
        'updated_at': story.updated_at.isoformat() if story.updated_at else None,
        'published_at': story.published_at.isoformat() if story.published_at else None,
    }


# For backward compatibility — keep class names, use functions internally
class StorySerializer:
    def __init__(self, instance):
        self.data = story_to_dict(instance)


class StoryListSerializer:
    def __init__(self, instances, many=False):
        if many:
            self.data = [story_list_to_dict(s) for s in instances]
        else:
            self.data = story_list_to_dict(instances)
